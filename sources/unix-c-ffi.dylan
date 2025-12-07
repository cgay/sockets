Module: sockets-impl

// TODO: non-Darwin platform differences

// This code was originally written using the macOS 15.5 SDK C header files and
// https://pubs.opengroup.org/onlinepubs/9799919799/idx/networking.html as references.

// --------------------------------------------------------------------------------
// Address resolution interfaces

define c-function c-inet-ntop
  c-name: "inet_ntop";
  parameter af  :: <c-int>;
  parameter src :: <c-void*>;
  parameter dst :: <c-char*>;
  parameter len :: <socklen-t>;
  result buffer :: <c-char*>;   // NULL = error
end c-function;

define c-function c-inet-pton
  c-name: "inet_pton";
  parameter af  :: <c-int>;
  parameter src :: <c-char*>;
  parameter dst :: <c-char*>;
  result status :: <c-int>;     // 1 = success, 0 = src invalid, -1 = af unknown
end c-function;

// https://pubs.opengroup.org/onlinepubs/9799919799/functions/htonl.html

define c-function c-htons       // host to network short
  c-name: "htons";
  parameter hostshort :: <c-unsigned-short>;
  result netshort :: <c-unsigned-short>;
end c-function;

define c-function c-ntohs       // network to host short
  c-name: "ntohs";
  parameter hostshort :: <c-unsigned-short>;
  result netshort :: <c-unsigned-short>;
end c-function;

// --------------------------------------------------------------------------------
// Sockets interfaces

// This enables callers to pass byte-storage-offset-address(buffer, i) to c-send/c-recv.
define simple-C-mapped-subtype <c-bytes> (<C-void*>)
  export-map <machine-word>,
    export-function: identity;
end;

define constant $somaxconn = 128;

define enum address-family ()
  $af-unspec = 0  "AF_UNSPEC";
  $af-unix   = 1  "AF_UNIX";
  $af-inet   = 2  "AF_INET";
  $af-inet6  = 30 "AF_INET6";  // TODO: 10 on Linux
end enum;

define enum socket-type ()
  $sock-stream    = 1 "SOCK_STREAM";
  $sock-dgram     = 2 "SOCK_DGRAM";
  $sock-raw       = 3 "SOCK_RAW";
  // $sock-rdm       = 4 "SOCK_RDM";       // Reliably Delivered Message (not POSIX)
  $sock-seqpacket = 5 "SOCK_SEQPACKET"; // Sequenced package stream
end enum;

define constant <socklen-t>  = <c-unsigned-int>; // 32 bits
define constant <socklen-t*> = <c-unsigned-int*>;

define c-struct <addrinfo>
  slot ai-flags     :: <c-int>;
  slot ai-family    :: <c-int>;
  slot ai-socktype  :: <c-int>;
  slot ai-protocol  :: <c-int>;
  constant slot ai-addrlen   :: <socklen-t>;
  constant slot ai-canonname :: <c-char*>;
  constant slot ai-addr      :: <sockaddr*>;
  constant slot ai-next      :: <addrinfo*>;
  pointer-type-name: <addrinfo*>;
end c-struct;

ignore(ai-flags, ai-addrlen);

define c-pointer-type <addrinfo**> => <addrinfo*>;

define c-function c-getaddrinfo
  c-name: "getaddrinfo";
  parameter nodename :: <c-char*>;
  parameter servname :: <c-char*>;
  parameter hints    :: <addrinfo*>;
  parameter res      :: <addrinfo**>;
  result status :: <c-int>;     // 0 = success
end c-function;

// Frees the entire linked list of addrinfos returned from c-getaddrinfo.
define c-function c-freeaddrinfo
  c-name: "freeaddrinfo";
  parameter ai :: <addrinfo*>;
end c-function;

define c-function c-socket
  c-name: "socket";
  parameter address-family :: <c-int>;
  parameter socket-type    :: <c-int>;
  parameter protocol       :: <c-int>;
  result file-descriptor   :: <c-int>; // -1 = error
end c-function;

define c-function c-listen
  c-name: "listen";
  parameter socket  :: <c-int>;
  parameter backlog :: <c-int>;
  result status :: <c-int>;     // 0 = success
end c-function;

// If macOS and FreeBSD ever start supporting posix_close we should use that instead
// because it seems to guarantee an uninterruptable close.
// https://pubs.opengroup.org/onlinepubs/9799919799/functions/close.html
define c-function c-close
  c-name: "close";
  parameter fd :: <c-int>;
  result status :: <c-int>;     // 0 = success
end c-function;

define c-struct <sockaddr>
  constant slot sa-len    :: <c-unsigned-char>;
  constant slot sa-family :: <c-unsigned-char>;
  array    slot sa-data   :: <c-char>, length: 14;
  pointer-type-name: <sockaddr*>;
end c-struct;

ignore(sa-len, sa-data, sa-data-setter);

define constant $sun-path-size = 104;

define c-struct <sockaddr-un>
        slot sun-len    :: <c-unsigned-char>;
        slot sun-family :: <c-unsigned-char>;
  array slot %sun-path   :: <c-char>, length: $sun-path-size;
  pointer-type-name: <sockaddr-un*>;
end c-struct;

ignore(<sockaddr-un>, sun-len, sun-family, sun-family-setter, sun-path, sun-len-setter);

// TODO: use copy-bytes!, which I noticed after writing this.
define function sun-path (sun :: <sockaddr-un*>) => (path :: <string>)
  let path = make(<byte-string>, size: $sun-path-size, fill: '\0');
  iterate loop (i = 0)
    if (i == $sun-path-size)
      socket-error("UNIX socket path not zero terminated");
    else
      let ch = %sun-path(sun, i);
      if (ch == 0)
        copy-sequence(path, end: i)
      else
        path[i] := as(<character>, ch);
        loop(i + 1)
      end
    end
  end iterate
end function;

define function sun-path-setter
    (path :: <string>, sun :: <sockaddr-un*>) => (path :: <string>)
  if (path.size + 1 > $sun-path-size)
    socket-error("UNIX socket path too long (max %d bytes)", $sun-path-size);
  end;
  for (ch in path,
       i from 0 below $sun-path-size)
    %sun-path(sun, i) := as(<integer>, path[i]);
  finally
    %sun-path(sun, i) := 0;
  end;
  path
end function;

/*
struct sockaddr_storage {
	__uint8_t       ss_len;         /* address length */
	sa_family_t     ss_family;      /* [XSI] address family */
	char                    __ss_pad1[_SS_PAD1SIZE];
	__int64_t       __ss_align;     /* force structure storage alignment */
	char                    __ss_pad2[_SS_PAD2SIZE];
};
*/
define c-struct <sockaddr-storage>
        slot ss-len    :: <c-unsigned-char>; // __uint8_t
        slot ss-family :: <c-unsigned-char>; // sa_family_t
  array slot ss-pad1   :: <c-char>, length: 112;
  pointer-type-name: <sockaddr-storage*>;
end c-struct;

ignore(ss-len, ss-family, ss-pad1, ss-len-setter, ss-family-setter, ss-pad1-setter);

define constant <in-port-t> = <c-unsigned-short>;

// The C IPv4 address structure.
define c-struct <sockaddr-in>
        slot sin-len    :: <c-unsigned-char>;
        slot sin-family :: <c-unsigned-char>;
        slot sin-port   :: <in-port-t>;
        slot sin-addr   :: <c-unsigned-int>, address-getter: sin-addr*; // 32 bits
  array slot sin-zero   :: <c-char>, length: 8;
  pointer-type-name: <sockaddr-in*>;
end c-struct;

ignore(sin-family, sin-family-setter, sin-addr, sin-len, sin-zero, sin-addr-setter, sin-len-setter, sin-zero-setter);

// The C IPv6 address structure.
define c-struct <sockaddr-in6>
        slot sin6-len      :: <c-unsigned-char>;
        slot sin6-family   :: <c-unsigned-char>;
        slot sin6-port     :: <in-port-t>;
        slot sin6-flowinfo :: <c-unsigned-int>; // 32 bits
  array slot sin6-addr     :: <c-char>, length: 16, address-getter: sin6-addr*;
        slot sin6-scope-id :: <c-unsigned-int>;
  pointer-type-name: <sockaddr-in6*>;
end c-struct;

ignore(sin6-len, sin6-family, sin6-port, sin6-flowinfo, sin6-addr, sin6-scope-id,
       sin6-len-setter, sin6-family-setter, sin6-port-setter, sin6-flowinfo-setter,
       sin6-addr-setter, sin6-scope-id-setter);

define c-function c-bind
  c-name: "bind";
  parameter sock-fd     :: <c-int>;
  parameter address     :: <sockaddr*>;
  parameter address-len :: <socklen-t>;
  result status :: <c-int>;     // 0 = success, -1 = error
end c-function;

define c-function c-accept
  c-name: "accept";
  parameter sock-fd     :: <c-int>;
  parameter address     :: <sockaddr*>;
  parameter address-len :: <socklen-t*>;
  result peer-fd :: <c-int>;    // -1 = error
end c-function;

define c-function c-recv
  c-name: "recv";
  parameter sock-fd :: <c-int>;
  parameter buffer  :: <c-bytes>;
  parameter length  :: <c-size-t>;
  parameter flags   :: <c-int>;
  result nbytes :: <c-ssize-t>;
end c-function;

define c-function c-send
  c-name: "send";
  parameter sock-fd :: <c-int>;
  parameter buffer  :: <c-bytes>;
  parameter length  :: <c-size-t>;
  parameter flags   :: <c-int>;
  result nbytes :: <c-ssize-t>; // -1 = error
end c-function;

define c-function c-recvfrom
  c-name: "recvfrom";
  parameter sock-fd    :: <c-int>;
  parameter buffer     :: <c-bytes>;
  parameter length     :: <c-size-t>;
  parameter flags      :: <c-int>;
  parameter source     :: <sockaddr*>;
  parameter source-len :: <socklen-t*>;
  result nbytes :: <c-ssize-t>;
end c-function;

define c-function c-sendto
  c-name: "sendto";
  parameter sock-fd  :: <c-int>;
  parameter message  :: <c-bytes>;
  parameter length   :: <c-size-t>;
  parameter flags    :: <c-int>;
  parameter dest     :: <sockaddr*>;
  parameter dest-len :: <socklen-t>;
  result nbytes :: <c-ssize-t>; // -1 = error
end c-function;

define c-function c-connect
  c-name: "connect";
  parameter sock-fd :: <c-int>;
  parameter sockaddr :: <sockaddr*>;
  parameter address-len :: <socklen-t>;
  result status :: <c-int>;
end c-function;

define c-function c-getsockopt
  c-name: "getsockopt";
  parameter socket      :: <c-int>;
  parameter level       :: <c-int>;
  parameter option-name :: <c-int>;
  parameter option-value :: <c-void*>;
  parameter option-len  :: <socklen-t*>;
  result status :: <c-int>;
end c-function;

define c-function c-setsockopt
  c-name: "setsockopt";
  parameter socket       :: <c-int>;
  parameter level        :: <c-int>;
  parameter option-name  :: <c-int>;
  parameter option-value :: <c-void*>;
  parameter option-len   :: <socklen-t>;
  result status :: <c-int>;
end c-function;

define c-function c-getsockname
  c-name: "getsockname";
  parameter socket :: <c-int>;
  parameter address :: <sockaddr*>;
  parameter address-len :: <socklen-t*>;
  result status :: <c-int>;
end c-function;

// --------------------------------------------------------------------------------
// Error interfaces

define c-function c-errno
  c-name: "sockets_errno";
  result errnum :: <c-int>;
end c-function;

// "An application that needs to examine the value of errno to determine the error should
// set it to 0 before a function call, then inspect it before a subsequent function
// call."
define c-function c-clear-errno
  c-name: "sockets_clear_errno";
end c-function;

define c-function c-h-errno
  c-name: "sockets_h_errno";
  result errnum :: <c-int>;
end c-function;

define c-function c-clear-h-errno
  c-name: "sockets_clear_h_errno";
end c-function;

// TODO: unignore
ignore(c-h-errno, c-clear-h-errno);

define c-function c-strerror-r
  c-name: "strerror_r";
  parameter errnum :: <c-int>;
  parameter strerrbuf :: <c-string>;
  parameter buflen :: <c-size-t>;
  result status :: <c-int>;
end c-function;
