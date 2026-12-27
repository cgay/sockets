Module: tls-sockets-impl
Synopsis: The functions in tls-helpers.c


// SSL* and SSL_CTX*
define C-subtype <ssl*> (<C-void*>) end;
define C-subtype <ssl-ctx*> (<C-void*>) end;

// So that the result of with-object-byte-storage can be passed.
define simple-C-mapped-subtype <c-bytes> (<C-void*>)
  export-map <machine-word>,
    export-function: identity;
end;

// Results of the functions that communicate, other than a number of bytes.
define constant $want-read  :: <integer> = -1;
define constant $want-write :: <integer> = -2;
define constant $failed     :: <integer> = -3;
define constant $system     :: <integer> = -4;
define constant $truncated  :: <integer> = -5;

define C-function c-tls-initialize
  c-name: "tls_initialize";
  result ok :: <C-int>;
end C-function;

define C-function c-tls-error-message
  c-name: "tls_error_message";
  parameter message :: <c-bytes>;
  parameter size    :: <C-int>;
end C-function;

define C-function c-tls-context-new
  c-name: "tls_context_new";
  parameter server          :: <C-int>;
  parameter minimum-version :: <C-int>;
  result context :: <ssl-ctx*>;
end C-function;

define C-function c-tls-context-set-protocols
  c-name: "tls_context_set_protocols";
  parameter context   :: <ssl-ctx*>;
  parameter protocols :: <c-bytes>;
  parameter size      :: <C-int>;
  result ok :: <C-int>;
end C-function;

define C-function c-tls-context-set-verify
  c-name: "tls_context_set_verify";
  parameter context :: <ssl-ctx*>;
  parameter file    :: <C-string>;
  result ok :: <C-int>;
end C-function;

define C-function c-tls-context-use-certificate
  c-name: "tls_context_use_certificate";
  parameter context :: <ssl-ctx*>;
  parameter file    :: <C-string>;
  result ok :: <C-int>;
end C-function;

define C-function c-tls-context-use-key
  c-name: "tls_context_use_key";
  parameter context :: <ssl-ctx*>;
  parameter file    :: <C-string>;
  result ok :: <C-int>;
end C-function;

define C-function c-tls-context-add-name
  c-name: "tls_context_add_name";
  parameter context :: <ssl-ctx*>;
  parameter pattern :: <C-string>;
  parameter other   :: <ssl-ctx*>;
  result ok :: <C-int>;
end C-function;

define C-function c-tls-context-free
  c-name: "tls_context_free";
  parameter context :: <ssl-ctx*>;
end C-function;

define C-function c-tls-new
  c-name: "tls_new";
  parameter context :: <ssl-ctx*>;
  parameter fd      :: <C-int>;
  parameter server  :: <C-int>;
  parameter host    :: <C-string>;
  result ssl :: <ssl*>;
end C-function;

define C-function c-tls-free
  c-name: "tls_free";
  parameter ssl :: <ssl*>;
end C-function;

define C-function c-tls-handshake
  c-name: "tls_handshake";
  parameter ssl :: <ssl*>;
  result status :: <C-int>;
end C-function;

define C-function c-tls-read
  c-name: "tls_read";
  parameter ssl   :: <ssl*>;
  parameter data  :: <c-bytes>;
  parameter start :: <C-int>;
  parameter count :: <C-int>;
  result status :: <C-int>;
end C-function;

define C-function c-tls-write
  c-name: "tls_write";
  parameter ssl   :: <ssl*>;
  parameter data  :: <c-bytes>;
  parameter start :: <C-int>;
  parameter count :: <C-int>;
  result status :: <C-int>;
end C-function;

define C-function c-tls-peek
  c-name: "tls_peek";
  parameter ssl :: <ssl*>;
  result status :: <C-int>;
end C-function;

define C-function c-tls-shutdown
  c-name: "tls_shutdown";
  parameter ssl :: <ssl*>;
  result status :: <C-int>;
end C-function;

define macro string-getter-definer
  { define string-getter ?:name ?c-name:expression }
    => { define C-function ?name
           c-name: ?c-name;
           parameter ssl    :: <ssl*>;
           parameter buffer :: <c-bytes>;
           parameter size   :: <C-int>;
           result length :: <C-int>;
         end C-function }
end macro;

define string-getter c-tls-protocol "tls_protocol";
define string-getter c-tls-server-name "tls_server_name";
define string-getter c-tls-version "tls_version";
define string-getter c-tls-certificate-problem "tls_certificate_problem";

if (c-tls-initialize() == 0)
  error("OpenSSL can't be initialized");
end;
