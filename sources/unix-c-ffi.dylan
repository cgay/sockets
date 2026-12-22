Module: sockets-impl

// Platform-independent C-FFI definitions.  Constants and C struct layouts that differ
// between platforms are in linux-c-ffi.dylan, bsd-c-ffi.dylan (Darwin and FreeBSD), and
// the *-constants.dylan files.  Each platform has its own .lid file.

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

// Returns the number of the network interface with the given name, or 0 if there is none.
define c-function c-if-nametoindex
  c-name: "if_nametoindex";
  parameter name :: <c-char*>;
  result index :: <c-unsigned-int>;
end c-function;

// Stores the name of the interface with the given number in `name`, which must have room
// for $if-namesize bytes.
define c-function c-if-indextoname
  c-name: "if_indextoname";
  parameter index :: <c-unsigned-int>;
  parameter name  :: <c-char*>;
  result name-or-null :: <c-char*>; // NULL = error
end c-function;

// IF_NAMESIZE, which includes the terminating NUL. The same on Linux, Darwin, and FreeBSD.
define constant $if-namesize = 16;

// --------------------------------------------------------------------------------
// Sockets interfaces

// This enables callers to pass byte-storage-offset-address(buffer, i) to c-send/c-recv.
define simple-C-mapped-subtype <c-bytes> (<C-void*>)
  export-map <machine-word>,
    export-function: identity;
end;

define enum socket-type ()
  $sock-stream    = 1 "SOCK_STREAM";
  $sock-dgram     = 2 "SOCK_DGRAM";
  $sock-raw       = 3 "SOCK_RAW";
  // $sock-rdm       = 4 "SOCK_RDM";       // Reliably Delivered Message (not POSIX)
  $sock-seqpacket = 5 "SOCK_SEQPACKET"; // Sequenced package stream
end enum;

define constant <socklen-t>  = <c-unsigned-int>; // 32 bits
define constant <socklen-t*> = <c-unsigned-int*>;

define constant <in-port-t> = <c-unsigned-short>;

// <addrinfo> and <addrinfo**> are defined in the platform-specific files because the
// order of the ai_addr and ai_canonname members differs.

define c-function c-getaddrinfo
  c-name: "getaddrinfo";
  parameter nodename :: <c-char*>;
  parameter servname :: <c-char*>;
  parameter hints    :: <addrinfo*>;
  parameter res      :: <addrinfo**>;
  result status :: <c-int>;     // 0 = success
end c-function;

// Returns a message describing a nonzero c-getaddrinfo return value.
define c-function c-gai-strerror
  c-name: "gai_strerror";
  parameter errcode :: <c-int>;
  result message :: <c-string>;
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

// <sockaddr>, <sockaddr-un>, <sockaddr-storage>, <sockaddr-in>, and <sockaddr-in6> are
// defined in the platform-specific files because BSD-derived systems have a length
// byte at the start of each struct and an 8-bit sa_family_t, while Linux has no length
// byte and a 16-bit sa_family_t.

// The offset of sun_path in struct sockaddr_un: a 16-bit family on Linux, or an 8-bit
// length and an 8-bit family on BSD-derived systems.
define constant $sun-path-offset = 2;

// Return the path in a sockaddr_un that was filled in by the OS, which said that the whole
// struct is `length` bytes long. The result is "" if the socket isn't bound to an address.
// If the path is an abstract address the result starts with a NUL character.
define function sun-path
    (sun :: <sockaddr-un*>, length :: <integer>) => (path :: <string>)
  // The path is not necessarily NUL-terminated.
  let limit = max(0, min(length - $sun-path-offset, $sun-path-size));
  let path = make(<byte-string>, size: limit, fill: '\0');
  // Mask because C chars may be signed.
  local method byte-at (i) logand(%sun-path(sun, i), #xff) end;
  let epos = if ($abstract-unix-addresses? & limit > 0 & byte-at(0) == 0)
               limit            // may contain more NULs
             else
               iterate loop (i = 0)
                 iff(i == limit | byte-at(i) == 0, i, loop(i + 1))
               end
             end;
  for (i from 0 below epos)
    path[i] := as(<character>, byte-at(i));
  end;
  copy-sequence(path, end: epos)
end function;

define function sun-path-setter
    (path :: <string>, sun :: <sockaddr-un*>) => (path :: <string>)
  let abstract? = $abstract-unix-addresses? & abstract-path?(path);
  if (path.empty?)
    socket-error("an unnamed UNIX socket address can't be used to bind, connect, or send");
  end;
  if (~abstract? & member?('\0', path))
    socket-error("UNIX socket path %= contains a NUL character", path);
  end;
  // An abstract address isn't NUL-terminated.
  let max-size = iff(abstract?, $sun-path-size, $sun-path-size - 1);
  if (path.size > max-size)
    socket-error("UNIX socket path %= too long (max %d bytes)", path, max-size);
  end;
  for (ch in path, i from 0)
    %sun-path(sun, i) := as(<integer>, ch);
  end;
  if (~abstract?)
    %sun-path(sun, path.size) := 0;
  end;
  path
end function;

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

// Values for the `flags` argument to send, recv, etc. that are the same on Linux, Darwin, and
// FreeBSD. The others are in the *-constants.dylan files.
define constant $msg-oob       = 1;
define constant $msg-peek      = 2;
define constant $msg-dontroute = 4;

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

define c-function c-shutdown
  c-name: "shutdown";
  parameter socket :: <c-int>;
  parameter how    :: <c-int>;
  result status :: <c-int>;     // 0 = success, -1 = error
end c-function;

// Values for the `how` argument to c-shutdown. The same on Linux, Darwin, and FreeBSD.
define enum shutdown-how ()
  $shut-rd   = 0 "SHUT_RD";
  $shut-wr   = 1 "SHUT_WR";
  $shut-rdwr = 2 "SHUT_RDWR";
end enum;

// struct linger has the same layout on Linux, Darwin, and FreeBSD.
define c-struct <linger>
  slot linger-onoff  :: <c-int>;
  slot linger-linger :: <c-int>;
  pointer-type-name: <linger*>;
end c-struct;

// --------------------------------------------------------------------------------
// poll

// struct pollfd has the same layout on Linux, Darwin, and FreeBSD. nfds_t does not, so
// <nfds-t> is defined in the platform-specific files.
define c-struct <pollfd>
  slot pollfd-fd      :: <c-int>;
  slot pollfd-events  :: <c-signed-short>;
  slot pollfd-revents :: <c-signed-short>;
  pointer-type-name: <pollfd*>;
end c-struct;

// Event bits for pollfd-events and pollfd-revents. The same on Linux, Darwin, and
// FreeBSD.
define constant $pollin   = #x01;
define constant $pollpri  = #x02;
define constant $pollout  = #x04;
define constant $pollerr  = #x08;   // revents only
define constant $pollhup  = #x10;   // revents only
define constant $pollnval = #x20;   // revents only

define c-function c-poll
  c-name: "poll";
  parameter fds     :: <pollfd*>;
  parameter nfds    :: <nfds-t>;
  parameter timeout :: <c-int>;   // milliseconds; -1 = wait forever
  result count :: <c-int>;        // number of ready fds, 0 = timed out, -1 = error
end c-function;

// --------------------------------------------------------------------------------
// Helpers in unix-helpers.c

// Returns 1 if fd is non-blocking, 0 if not, -1 on error.
define c-function c-get-nonblocking
  c-name: "sockets_get_nonblocking";
  parameter fd :: <c-int>;
  result status :: <c-int>;
end c-function;

define c-function c-set-nonblocking
  c-name: "sockets_set_nonblocking";
  parameter fd :: <c-int>;
  parameter nonblocking :: <c-int>;
  result status :: <c-int>;     // 0 = success, -1 = error
end c-function;

define c-function c-monotonic-milliseconds
  c-name: "sockets_monotonic_milliseconds";
  result milliseconds :: <c-signed-long>;
end c-function;

define c-function c-get-timeval-option
  c-name: "sockets_get_timeval_option";
  parameter fd           :: <c-int>;
  parameter level        :: <c-int>;
  parameter option-name  :: <c-int>;
  parameter microseconds :: <c-signed-long*>;
  result status :: <c-int>;
end c-function;

define c-function c-set-timeval-option
  c-name: "sockets_set_timeval_option";
  parameter fd           :: <c-int>;
  parameter level        :: <c-int>;
  parameter option-name  :: <c-int>;
  parameter microseconds :: <c-signed-long>;
  result status :: <c-int>;
end c-function;

// Returns a non-negative number that identifies the socket file `path`, or -1 if it
// doesn't exist or isn't a socket.
define c-function c-socket-file-id
  c-name: "sockets_socket_file_id";
  parameter path :: <c-char*>;
  result id :: <c-signed-long>;
end c-function;

// Deletes the socket file `path` if its id is still `id`.
define c-function c-remove-socket-file
  c-name: "sockets_remove_socket_file";
  parameter path :: <c-char*>;
  parameter id   :: <c-signed-long>;
  result status :: <c-int>;     // 0 = deleted, -1 = not deleted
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

// c-strerror-r is defined in the platform-specific files because glibc's strerror_r is
// the GNU variant, which returns a char*.
