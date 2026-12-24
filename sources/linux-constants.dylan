Module: sockets-impl

// Linux constant values, taken from the glibc and kernel headers (sys/socket.h,
// netinet/tcp.h, sys/un.h, etc).

define constant $somaxconn = 4096;

define enum address-family ()
  $af-unspec = 0  "AF_UNSPEC";
  $af-unix   = 1  "AF_UNIX";
  $af-inet   = 2  "AF_INET";
  $af-inet6  = 10 "AF_INET6";
end enum;

// getaddrinfo error codes. EAI_SYSTEM means "check errno" (glibc netdb.h).
define constant $eai-system = -11;
define constant $eai-noname = -2;
define constant $eai-nodata = -5;

// errno values (asm-generic/errno-base.h and asm-generic/errno.h). EWOULDBLOCK is the same as EAGAIN.
define constant $eagain       = 11;
define constant $epipe        = 32;
define constant $einprogress  = 115;
define constant $eaddrinuse   = 98;
define constant $econnreset   = 104;
define constant $etimedout    = 110;
define constant $econnrefused = 111;
define constant $enobufs      = 105;
define constant $enotconn     = 107;

// Flags for send, recv, etc. (sys/socket.h). See also unix-c-ffi.dylan.
define constant $msg-waitall = #x100;
define constant $msg-eor     = #x80;

define constant $pollrdhup = #x2000; // the peer has sent end of input (poll.h)

define constant $sun-path-size = 108;

// Whether a unix domain socket address may be "abstract": a name that starts with a NUL
// byte and doesn't refer to a file. Only Linux has these.
define constant $abstract-unix-addresses? :: <boolean> = #t;

define constant $c-sol-socket = 1;

// Socket option values ("option_name" in POSIX terms). #f means the option is not
// available on this platform; using it signals <socket-error>. These are used to make
// the <socket-option> instances in unix-sockets.dylan.
define constant $c-udp-nocksum = #f;
define constant $c-tcp-nodelay = 1;
define constant $c-tcp-maxseg = 2;
define constant $c-tcp-nopush = #f;          // TCP_CORK (3) is similar
define constant $c-tcp-noopt = #f;
define constant $c-tcp-keepalive = #f;       // use $tcp-keepidle
define constant $c-tcp-keepidle = 4;
define constant $c-tcp-connectiontimeout = #f; // TCP_USER_TIMEOUT (18) is similar
define constant $c-persist-timeout = #f;
define constant $c-tcp-rxt = #f;
define constant $c-tcp-rxt-findrop = #f;
define constant $c-tcp-keepintvl = 5;
define constant $c-tcp-keepcnt = 6;
define constant $c-tcp-sendmoreacks = #f;
define constant $c-tcp-enable-ecn = #f;
define constant $c-tcp-fastopen = 23;
define constant $c-tcp-connection-info = #f; // TCP_INFO (11) is similar
define constant $c-tcp-notsent-lowat = 25;
define constant $c-so-acceptconn = 30;
define constant $c-so-broadcast = 6;
define constant $c-so-debug = 1;
define constant $c-so-dontroute = 5;
define constant $c-so-error = 4;
define constant $c-so-keepalive = 9;
define constant $c-so-linger = 13;
define constant $c-so-linger-sec = #f;
define constant $c-so-oobinline = 10;
define constant $c-so-reuseaddr = 2;
define constant $c-so-sndbuf = 7;
define constant $c-so-rcvbuf = 8;
define constant $c-so-sndlowat = 19;
define constant $c-so-rcvlowat = 18;
define constant $c-so-sndtimeo = 21;
define constant $c-so-rcvtimeo = 20;
define constant $c-so-type = 3;
