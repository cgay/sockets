Module: sockets-impl

// Darwin (macOS) constant values, taken from the macOS 15.5 SDK headers.

define constant $somaxconn = 128;

define enum address-family ()
  $af-unspec = 0  "AF_UNSPEC";
  $af-unix   = 1  "AF_UNIX";
  $af-inet   = 2  "AF_INET";
  $af-inet6  = 30 "AF_INET6";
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

define constant $pollrdhup = 0; // POLLHUP is used for this (poll.h)

define constant $sun-path-size = 104;

// Whether a unix domain socket address may be "abstract": a name that starts with a NUL
// byte and doesn't refer to a file. Only Linux has these.
define constant $abstract-unix-addresses? :: <boolean> = #f;

define constant $c-sol-socket = #xffff;

// Socket option values ("option_name" in POSIX terms). #f means the option is not
// available on this platform; using it signals <socket-error>. These are used to make
// the <socket-option> instances in unix-sockets.dylan.
define constant $c-udp-nocksum = 1;
define constant $c-tcp-nodelay = 1;
define constant $c-tcp-maxseg = 2;
define constant $c-tcp-nopush = 4;
define constant $c-tcp-noopt = 8;
define constant $c-tcp-keepalive = #x10;
define constant $c-tcp-keepidle = #x10;      // TCP_KEEPALIVE is the idle time on Darwin
define constant $c-tcp-connectiontimeout = #x20;
define constant $c-persist-timeout = #x40;
define constant $c-tcp-rxt = #x80;
define constant $c-tcp-rxt-findrop = #x100;
define constant $c-tcp-keepintvl = #x101;
define constant $c-tcp-keepcnt = #x102;
define constant $c-tcp-sendmoreacks = #x103;
define constant $c-tcp-enable-ecn = #x104;
define constant $c-tcp-fastopen = #x105;
define constant $c-tcp-connection-info = #x106;
define constant $c-tcp-notsent-lowat = #x201;
define constant $c-so-acceptconn = #f;       // SO_ACCEPTCONN (2) exists but getsockopt rejects it
define constant $c-so-broadcast = #x20;
define constant $c-so-debug = 1;
define constant $c-so-dontroute = #x10;
define constant $c-so-error = #x1007;
define constant $c-so-keepalive = 8;
define constant $c-so-linger = #x80;
define constant $c-so-linger-sec = #x1080;
define constant $c-so-oobinline = #x100;
define constant $c-so-reuseaddr = 4;
define constant $c-so-sndbuf = #x1001;
define constant $c-so-rcvbuf = #x1002;
define constant $c-so-sndlowat = #x1003;
define constant $c-so-rcvlowat = #x1004;
define constant $c-so-sndtimeo = #x1005;
define constant $c-so-rcvtimeo = #x1006;
define constant $c-so-type = #x1008;
