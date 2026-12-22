Module: sockets-impl

// FreeBSD constant values. These have been compared with the headers in the FreeBSD source
// (sys/socket.h, sys/errno.h, sys/un.h, netinet/tcp.h, and netdb.h) for releases 13.5 and
// 14.3 and the main branch as of December 2026, but this library has never been built or
// tested on FreeBSD.

define constant $somaxconn = 128;

define enum address-family ()
  $af-unspec = 0  "AF_UNSPEC";
  $af-unix   = 1  "AF_UNIX";
  $af-inet   = 2  "AF_INET";
  $af-inet6  = 28 "AF_INET6";
end enum;

// getaddrinfo error codes. EAI_SYSTEM means "check errno" (netdb.h).
define constant $eai-system = 11;
define constant $eai-noname = 8;
define constant $eai-nodata = 7;

// errno values (sys/errno.h). EWOULDBLOCK is the same as EAGAIN.
define constant $eagain       = 35;
define constant $epipe        = 32;
define constant $einprogress  = 36;
define constant $eaddrinuse   = 48;
define constant $econnreset   = 54;
define constant $etimedout    = 60;
define constant $econnrefused = 61;
define constant $enobufs      = 55;
define constant $enotconn     = 57;

// Flags for send, recv, etc. (sys/socket.h). See also unix-c-ffi.dylan.
define constant $msg-waitall = #x40;
define constant $msg-eor     = #x8;

define constant $pollrdhup = #x4000; // the peer has sent end of input (poll.h)

define constant $sun-path-size = 104;

// Whether a unix domain socket address may be "abstract": a name that starts with a NUL
// byte and doesn't refer to a file. Only Linux has these.
define constant $abstract-unix-addresses? :: <boolean> = #f;

define constant $c-sol-socket = #xffff;

// Socket option values ("option_name" in POSIX terms). #f means the option is not
// available on this platform; using it signals <socket-error>. These are used to make
// the <socket-option> instances in unix-sockets.dylan.
define constant $c-udp-nocksum = #f;
define constant $c-tcp-nodelay = 1;
define constant $c-tcp-maxseg = 2;
define constant $c-tcp-nopush = 4;
define constant $c-tcp-noopt = 8;
define constant $c-tcp-keepalive = #f;       // use $tcp-keepidle
define constant $c-tcp-keepidle = #x100;
define constant $c-tcp-connectiontimeout = #f;
define constant $c-persist-timeout = #f;
define constant $c-tcp-rxt = #f;
define constant $c-tcp-rxt-findrop = #f;
define constant $c-tcp-keepintvl = #x200;
define constant $c-tcp-keepcnt = #x400;
define constant $c-tcp-sendmoreacks = #f;
define constant $c-tcp-enable-ecn = #f;
define constant $c-tcp-fastopen = #x401;
define constant $c-tcp-connection-info = #f; // TCP_INFO (0x20) is similar
define constant $c-tcp-notsent-lowat = #f;
define constant $c-so-acceptconn = 2;
define constant $c-so-broadcast = #x20;
define constant $c-so-debug = 1;
define constant $c-so-dontroute = #x10;
define constant $c-so-error = #x1007;
define constant $c-so-keepalive = 8;
define constant $c-so-linger = #x80;
define constant $c-so-linger-sec = #f;
define constant $c-so-oobinline = #x100;
define constant $c-so-reuseaddr = 4;
define constant $c-so-sndbuf = #x1001;
define constant $c-so-rcvbuf = #x1002;
define constant $c-so-sndlowat = #x1003;
define constant $c-so-rcvlowat = #x1004;
define constant $c-so-sndtimeo = #x1005;
define constant $c-so-rcvtimeo = #x1006;
define constant $c-so-type = #x1008;
