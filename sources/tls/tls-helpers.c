/* The parts of tls-sockets that are easier in C: OpenSSL functions that are macros, callbacks, and
   finding out why a call failed, which has to be done before any other call. */

#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include <openssl/crypto.h>
#include <openssl/err.h>
#include <openssl/ssl.h>
#include <openssl/x509v3.h>

/* All definitions that are intended to be called by Dylan code begin with "tls_". */

/* Results of the functions that communicate. Any others are the number of bytes, where 0 means end
   of input. These are also in tls-c-ffi.dylan. */
#define TLS_WANT_READ   -1      /* Try again when there is input. */
#define TLS_WANT_WRITE  -2      /* Try again when output is possible. */
#define TLS_FAILED      -3      /* See tls_error_message. */
#define TLS_SYSTEM      -4      /* A system call failed. See errno. */
#define TLS_TRUNCATED   -5      /* The connection was closed without a close_notify alert. */

static int result (SSL *ssl, int status) {
  int saved_errno = errno;
  switch (SSL_get_error(ssl, status)) {
  case SSL_ERROR_NONE:
    return status;
  case SSL_ERROR_ZERO_RETURN:
    return 0;
  case SSL_ERROR_WANT_READ:
    return TLS_WANT_READ;
  case SSL_ERROR_WANT_WRITE:
    return TLS_WANT_WRITE;
  case SSL_ERROR_SYSCALL:
    /* This is how OpenSSL 1.1 reports it. */
    if (saved_errno == 0) {
      return TLS_TRUNCATED;
    }
    errno = saved_errno;
    return TLS_SYSTEM;
  default:
#ifdef SSL_R_UNEXPECTED_EOF_WHILE_READING
    if (ERR_GET_REASON(ERR_peek_error()) == SSL_R_UNEXPECTED_EOF_WHILE_READING) {
      ERR_clear_error();
      return TLS_TRUNCATED;
    }
#endif
    return TLS_FAILED;
  }
}

/* SSL_get_error looks at the queue of errors, so it must be empty before each call. */
static void prepare (void) {
  ERR_clear_error();
  errno = 0;
}

int tls_handshake (SSL *ssl) {
  prepare();
  return result(ssl, SSL_do_handshake(ssl));
}

int tls_read (SSL *ssl, char *data, int start, int count) {
  prepare();
  return result(ssl, SSL_read(ssl, data + start, count));
}

int tls_write (SSL *ssl, const char *data, int start, int count) {
  prepare();
  return result(ssl, SSL_write(ssl, data + start, count));
}

/* Returns a positive number if there is data to read. */
int tls_peek (SSL *ssl) {
  char byte;
  prepare();
  return result(ssl, SSL_peek(ssl, &byte, 1));
}

/* Send a close_notify alert if that hasn't been done. */
int tls_shutdown (SSL *ssl) {
  int status;
  if (SSL_get_shutdown(ssl) & SSL_SENT_SHUTDOWN) {
    return 0;
  }
  prepare();
  status = SSL_shutdown(ssl);
  return status >= 0 ? 0 : result(ssl, status);
}

/* Store a description of the first error since the last call, and forget the others. */
void tls_error_message (char *message, int size) {
  unsigned long code = ERR_get_error();
  const char *reason = code == 0 ? "unknown error" : ERR_reason_error_string(code);
  if (reason != NULL) {
    strncpy(message, reason, size - 1);
    message[size - 1] = '\0';
  } else {
    ERR_error_string_n(code, message, size);
  }
  ERR_clear_error();
}

/* ------------------------------------------------------------------------------------------------
   Contexts */

struct name {
  struct name *next;
  SSL_CTX *context;
  char pattern[];
};

struct context_data {
  unsigned char *protocols;     /* Each is preceded by its length. */
  unsigned int protocols_size;
  struct name *names;
};

static int data_index = -1;

static void free_data (void *parent, void *ptr, CRYPTO_EX_DATA *ad, int index, long argl,
                       void *argp) {
  struct context_data *data = ptr;
  if (data != NULL) {
    struct name *name = data->names;
    while (name != NULL) {
      struct name *next = name->next;
      SSL_CTX_free(name->context);
      free(name);
      name = next;
    }
    free(data->protocols);
    free(data);
  }
}

static struct context_data *get_data (SSL_CTX *context) {
  return SSL_CTX_get_ex_data(context, data_index);
}

/* Choose the first of the server's protocols that the client has. */
static int select_protocol (SSL *ssl, const unsigned char **out, unsigned char *out_size,
                            const unsigned char *in, unsigned int in_size, void *arg) {
  struct context_data *data = get_data(SSL_get_SSL_CTX(ssl));
  unsigned char *selected;
  if (data->protocols == NULL) {
    return SSL_TLSEXT_ERR_NOACK;
  }
  if (SSL_select_next_proto(&selected, out_size, data->protocols, data->protocols_size,
                            in, in_size) != OPENSSL_NPN_NEGOTIATED) {
    return SSL_TLSEXT_ERR_ALERT_FATAL;  /* RFC 7301, section 3.2 */
  }
  *out = selected;
  return SSL_TLSEXT_ERR_OK;
}

/* "*.example.com" matches names with one more label. */
static int name_matches (const char *pattern, const char *name) {
  if (strncmp(pattern, "*.", 2) == 0) {
    const char *dot = strchr(name, '.');
    return dot != NULL && dot != name && strcasecmp(pattern + 1, dot) == 0;
  }
  return strcasecmp(pattern, name) == 0;
}

/* Use the certificate for the name that the client asks for. */
static int select_context (SSL *ssl, int *alert, void *arg) {
  const char *server_name = SSL_get_servername(ssl, TLSEXT_NAMETYPE_host_name);
  struct context_data *data = arg;
  struct name *name;
  if (server_name != NULL) {
    for (name = data->names; name != NULL; name = name->next) {
      if (name_matches(name->pattern, server_name)) {
        return SSL_set_SSL_CTX(ssl, name->context) != NULL
          ? SSL_TLSEXT_ERR_OK : SSL_TLSEXT_ERR_ALERT_FATAL;
      }
    }
  }
  return SSL_TLSEXT_ERR_OK;
}

/* The default is to ask for the password on the terminal. */
static int no_password (char *buf, int size, int rwflag, void *arg) {
  return -1;
}

/* Must be called before the other functions, by one thread. Returns 0 if there is an error. */
int tls_initialize (void) {
  /* By default OpenSSL frees everything it uses when the program exits, although other threads may
     still be using it, and that can crash. The system frees it all in any case. */
#ifdef OPENSSL_INIT_NO_ATEXIT
  if (!OPENSSL_init_crypto(OPENSSL_INIT_NO_ATEXIT, NULL)) {
    return 0;
  }
#endif
  data_index = SSL_CTX_get_ex_new_index(0, NULL, NULL, NULL, free_data);
  return data_index >= 0;
}

SSL_CTX *tls_context_new (int server, int minimum_version) {
  SSL_CTX *context;
  struct context_data *data;
  prepare();
  context = SSL_CTX_new(server ? TLS_server_method() : TLS_client_method());
  if (context == NULL) {
    return NULL;
  }
  data = calloc(1, sizeof *data);
  if (data == NULL || !SSL_CTX_set_ex_data(context, data_index, data)) {
    free(data);
    SSL_CTX_free(context);
    return NULL;
  }
  if (!SSL_CTX_set_min_proto_version(context,
                                     minimum_version == 13 ? TLS1_3_VERSION : TLS1_2_VERSION)) {
    SSL_CTX_free(context);
    return NULL;
  }
  /* Each write may use a different buffer, and send only some of the data. */
  SSL_CTX_set_mode(context, SSL_MODE_ENABLE_PARTIAL_WRITE | SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER
                   | SSL_MODE_RELEASE_BUFFERS);
  SSL_CTX_set_options(context, SSL_OP_NO_COMPRESSION | SSL_OP_NO_RENEGOTIATION);
  SSL_CTX_set_default_passwd_cb(context, no_password);
  if (server) {
    /* Without this, sessions can't be resumed if client certificates are ever used. */
    SSL_CTX_set_session_id_context(context, (const unsigned char *) "tls-sockets", 11);
    SSL_CTX_set_alpn_select_cb(context, select_protocol, NULL);
    SSL_CTX_set_tlsext_servername_callback(context, select_context);
    SSL_CTX_set_tlsext_servername_arg(context, data);
  }
  return context;
}

/* `protocols` has the length of each protocol in a byte before it. Returns 0 on failure. */
int tls_context_set_protocols (SSL_CTX *context, const char *protocols, int size) {
  struct context_data *data = get_data(context);
  prepare();
  if (SSL_CTX_set_alpn_protos(context, (const unsigned char *) protocols, size) != 0) {
    return 0;
  }
  data->protocols = malloc(size);
  if (data->protocols == NULL) {
    return 0;
  }
  memcpy(data->protocols, protocols, size);
  data->protocols_size = size;
  return 1;
}

/* Check the server's certificate, using the certificate authorities in a file, or the system's if
   it's empty. */
int tls_context_set_verify (SSL_CTX *context, const char *file) {
  prepare();
  SSL_CTX_set_verify(context, SSL_VERIFY_PEER, NULL);
  return file[0] == '\0'
    ? SSL_CTX_set_default_verify_paths(context)
    : SSL_CTX_load_verify_locations(context, file, NULL);
}

/* The file has the server's certificate, followed by any others needed to verify it. */
int tls_context_use_certificate (SSL_CTX *context, const char *file) {
  prepare();
  return SSL_CTX_use_certificate_chain_file(context, file) == 1;
}

/* Also checks that the key is for the certificate. */
int tls_context_use_key (SSL_CTX *context, const char *file) {
  prepare();
  return SSL_CTX_use_PrivateKey_file(context, file, SSL_FILETYPE_PEM) == 1
    && SSL_CTX_check_private_key(context) == 1;
}

/* Must not be called after the context is in use. */
int tls_context_add_name (SSL_CTX *context, const char *pattern, SSL_CTX *other) {
  struct context_data *data = get_data(context);
  struct name **end = &data->names;
  struct name *name = malloc(sizeof *name + strlen(pattern) + 1);
  if (name == NULL) {
    return 0;
  }
  strcpy(name->pattern, pattern);
  name->next = NULL;
  name->context = other;
  SSL_CTX_up_ref(other);
  while (*end != NULL) {
    end = &(*end)->next;
  }
  *end = name;
  return 1;
}

/* Connections that use the context keep it until they are closed. */
void tls_context_free (SSL_CTX *context) {
  SSL_CTX_free(context);
}

/* ------------------------------------------------------------------------------------------------
   Connections */

/* `host` is the name or address of the server, or empty in a server or if it isn't known. */
SSL *tls_new (SSL_CTX *context, int fd, int server, const char *host) {
  SSL *ssl;
  int ok = 1;
  prepare();
  ssl = SSL_new(context);
  if (ssl == NULL) {
    return NULL;
  }
  ok = SSL_set_fd(ssl, fd);
  if (server) {
    SSL_set_accept_state(ssl);
  } else {
    SSL_set_connect_state(ssl);
    if (ok && host[0] != '\0') {
      /* This fails if it isn't an address, which can't be sent as the name of the server. */
      if (!X509_VERIFY_PARAM_set1_ip_asc(SSL_get0_param(ssl), host)) {
        ERR_clear_error();
        SSL_set_hostflags(ssl, X509_CHECK_FLAG_NO_PARTIAL_WILDCARDS);
        ok = SSL_set1_host(ssl, host) && SSL_set_tlsext_host_name(ssl, host);
      }
    }
  }
  if (!ok) {
    SSL_free(ssl);
    return NULL;
  }
  return ssl;
}

void tls_free (SSL *ssl) {
  SSL_free(ssl);
  ERR_clear_error();
}

/* These store a string, and return its length, which is 0 if there is none or it doesn't fit. */

static int store (char *buffer, int size, const char *string, unsigned int length) {
  if (string == NULL || length > (unsigned int) size) {
    return 0;
  }
  memcpy(buffer, string, length);
  return length;
}

int tls_protocol (SSL *ssl, char *buffer, int size) {
  const unsigned char *protocol;
  unsigned int length;
  SSL_get0_alpn_selected(ssl, &protocol, &length);
  return store(buffer, size, (const char *) protocol, length);
}

int tls_server_name (SSL *ssl, char *buffer, int size) {
  const char *name = SSL_get_servername(ssl, TLSEXT_NAMETYPE_host_name);
  return store(buffer, size, name, name == NULL ? 0 : strlen(name));
}

int tls_version (SSL *ssl, char *buffer, int size) {
  const char *version = SSL_get_version(ssl);
  return store(buffer, size, version, strlen(version));
}

/* What was wrong with the server's certificate. Returns 0 if nothing was, or if it doesn't matter
   because certificates aren't checked. OpenSSL has a result even then. */
int tls_certificate_problem (SSL *ssl, char *buffer, int size) {
  long status = SSL_get_verify_result(ssl);
  if (status == X509_V_OK || SSL_get_verify_mode(ssl) == SSL_VERIFY_NONE) {
    return 0;
  } else {
    const char *problem = X509_verify_cert_error_string(status);
    return store(buffer, size, problem, strlen(problem));
  }
}
