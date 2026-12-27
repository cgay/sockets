Module: dylan-user

define library sockets
  use c-ffi;
  use common-dylan;
  use io;
  use strings;
  use system;
  use time;
  use uncommon-dylan;

  export
    sockets,                    // High level API
    posix-sockets,              // Low level POSIX API.
    socket-extensions;          // For libraries that define classes of sockets.
end library;

// This module is separated out so that its names can be exported from both sockets and
// posix-sockets without conflict and users don't have to use it explicitly.
define module socket-shared
  create
    // Addresses
    <socket-address>,
      address-string,
      address-family,
      address-equal?,
      wildcard-address?,
      <unix-address>,
      <ip-address>,
        <ipv4-address>,
        <ipv6-address>,
          address-zone,
        <host>,
          host-name,
          host-addresses,

    host-and-port,
    host-port-string,
    resolve-host,

    // Buffers
    <bytes>,
    <socket-buffer>,
    buffer-data, buffer-data-setter,
    buffer-bpos, buffer-bpos-setter,
    buffer-epos, buffer-epos-setter,

    // Non-streaming read/write uses receive/send teriminology because read/write is
    // taken by the streams APIs.
    receive-line, receive-line-bounds, $crlf-only, $lf-only, $crlf-or-lf,
    receive-bytes,
    receive-byte,
    send-bytes,
    $msg-dontroute, $msg-eor, $msg-oob, $msg-peek, $msg-waitall,

    // Waiting and timeouts
    <timeout>,
    wait-for-socket,
    shutdown,

    // Errors
    <socket-error>,
      socket-error-errno,
      socket-error-bytes-sent,
    <address-in-use-error>,
    <connection-refused-error>,
    <connection-reset-error>,
    <socket-timeout-error>,
    <address-lookup-error>,
      address-lookup-error-status,
    <host-not-found-error>;
end module socket-shared;

// Low-level POSIX socket interface. This provides a slightly higher-level API than
// direct C-FFI calls:
//
// (1) It signals errors instead of returning -1 or other integer error value.
// (2) It accepts and returns <socket-address> objects instead of requiring the use of
//     <sockaddr*> et al.
define module posix-sockets
  use socket-shared, export: all;

  create
    $af-unspec, $af-unix, $af-inet, $af-inet6,
    $sock-stream, $sock-dgram, $sock-raw, $sock-seqpacket,
    $somaxconn,

    // C-FFI bindings for POSIX calls. Some have variants without the "c-" prefix which
    // are slightly higher level. Those are probably what you want.
    c-inet-ntop, inet-ntop,     // network to presentation
    c-inet-pton, inet-pton,     // presentation to network
    c-htons,                    // host to network short
    c-ntohs,                    // network to host short
    c-getaddrinfo, get-address-info,
    <addrinfo>, <addrinfo*>, <addrinfo**>,
      ai-flags, ai-flags-setter,
      ai-family, ai-family-setter,
      ai-socktype, ai-socktype-setter,
      ai-protocol, ai-protocol-setter,
      ai-addrlen, ai-addr, ai-canonname, ai-next,
    address-info-socket-address,
    c-gai-strerror,
    c-freeaddrinfo,
    // posix-accept isn't named "accept" so that a module can use both this module and the
    // sockets module, which exports accept.
    c-accept, posix-accept,
    c-bind, bind,
    c-close,
    c-connect, connect,
    c-listen, listen,
    c-socket, socket,
    c-recv, c-recvfrom,
    c-send, c-sendto,
    c-getsockname,
    c-getsockopt, c-setsockopt,
    c-shutdown, $shut-rd, $shut-wr, $shut-rdwr,
    c-poll, <pollfd>, <pollfd*>, pollfd-fd, pollfd-events, pollfd-revents,
      pollfd-fd-setter, pollfd-events-setter, pollfd-revents-setter,
      $pollin, $pollpri, $pollout, $pollerr, $pollhup, $pollnval,
    descriptor-nonblocking?, descriptor-nonblocking?-setter,
    c-errno,
    c-clear-errno,
    c-strerror-r,

    // Socket addresses in C
    <sockaddr*>, <sockaddr-storage>, <sockaddr-storage*>,
    sockaddr-address-and-port,
    with-sockaddr;

/* POSIX calls that have no binding here:
    accept4()
    getnameinfo()
    getpeername()
    ppoll()
    pselect()
    read()
    recvmsg()
    select()
    sendmsg()
    sockatmark()
    socketpair()
    write()

    endhostent()
    endnetent()
    endprotoent()
    endservent()
    getnetbyaddr()
    getprotobynumber()
    getservbyport()
    inet_addr()
    inet_ntoa()
    sethostent()
    setnetent()
    setprotoent()
    setservent()
*/
end module posix-sockets;

// High-level socket interface
define module sockets
  use socket-shared, export: all;
  create
    <socket>,                   // abstract
    <client-socket>,
    <server-socket>,
    <tcp-client-socket>,
    <tcp-server-socket>,
    <udp-client-socket>,
    <udp-server-socket>,
    <unix-client-socket>,
    <unix-server-socket>,
    <unix-datagram-client-socket>,
    <unix-datagram-server-socket>,

    socket-address,
    socket-port,
    socket-descriptor,
    socket-option, socket-option-setter,
    socket-timeout, socket-timeout-setter,
    socket-input-buffer,

    accept,
    with-socket,

    // Streams
    <socket-stream>,
      stream-socket,

    <invalid-ip-address>,

    // Socket options
    $persist-timeout,
    $so-acceptconn,
    $so-broadcast,
    $so-debug,
    $so-dontroute,
    $so-error,
    $so-keepalive,
    $so-linger,
    $so-linger-sec,
    $so-oobinline,
    $so-rcvbuf,
    $so-rcvlowat,
    $so-rcvtimeo,
    $so-reuseaddr,
    $so-sndbuf,
    $so-sndlowat,
    $so-sndtimeo,
    $so-type,
    $tcp-connection-info,
    $tcp-connectiontimeout,
    $tcp-enable-ecn,
    $tcp-fastopen,
    $tcp-keepalive,
    $tcp-keepidle,
    $tcp-keepcnt,
    $tcp-keepintvl,
    $tcp-maxseg,
    $tcp-nodelay,
    $tcp-noopt,
    $tcp-nopush,
    $tcp-notsent-lowat,
    $tcp-rxt,
    $tcp-rxt-findrop,
    $tcp-sendmoreacks,
    $udp-nocksum;
end module sockets;

// For use by libraries that define their own subclasses of <client-socket>, such as
// tls-sockets.
define module socket-extensions
  create
    buffer-ensure-space,
    close-quietly,
    deadline-timeout,
    release-descriptor,
    socket-error,
    socket-error-bytes-sent-setter,
    socket-timeout-error,
    timeout-deadline,
    unix-socket-error;
end module socket-extensions;

define module sockets-impl
  use socket-shared;
  use posix-sockets;
  use sockets;
  use socket-extensions;

  use byte-storage;
  use byte-vector;
  use c-ffi;
  use common-dylan;
  use format,
    import: { format-to-string };
  use locators;
  use operating-system;
  use print;
  use streams,
    import: { <buffer>,
              <byte-character>,
              buffer-dirty?-setter,
              buffer-end, buffer-end-setter,
              buffer-next, buffer-next-setter,
              buffer-size,
              buffer-start, buffer-start-setter,
              copy-into-buffer!,
              do-force-output-buffers,
              do-next-input-buffer,
              force-output,
              force-output-buffers,
              get-input-buffer,
              stream-at-end?,
              stream-input-available?,
              stream-open?,
              synchronize-output };
  use streams-internals,
    import: { <double-buffered-stream>,
              <general-typed-stream>,
              readable?,
              stream-input-buffer, stream-input-buffer-setter,
              stream-output-buffer, stream-output-buffer-setter,
              writable? };
  use strings;
  use time,
    import: { monotonic-nanoseconds };
  use uncommon-utils;
end module sockets-impl;
