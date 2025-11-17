Module: dylan-user

define library sockets
  use c-ffi;
  use common-dylan;
  use io;
  use strings;
  use system;
  use uncommon-dylan;

  export
    sockets,                    // High level API
    posix-sockets,              // Low level POSIX API.
    sockets-impl;
end library;

// This module is separated out so that its names can be exported from both sockets and
// posix-sockets without conflict. That way users don't have to use it explicitly.
define module socket-addresses
  create
    <socket-address>,
      address-string,
      address-family,
      address-equal?,
      <ip-address>,
        address-port,
        <ipv4-address>,
        <ipv6-address>,
          address-zone,
        <host-address>,
          host-name,
          host-addresses,
      <unix-address>,
        address-path,
    host-port-string,
    resolve-host;
end module;

// Low-level POSIX socket interface. This provides a slightly higher-level API than
// direct C-FFI calls:
//
// (1) It signals errors instead of returning -1 or other integer error value.
// (2) It accepts and returns <socket-address> objects instead of requiring the use of
//     <sockaddr*> et al.
define module posix-sockets
  use socket-addresses, export: all;

  create
    $af-unspec, $af-unix, $af-inet, $af-inet6,
    $sock-stream, $sock-dgram, $sock-raw, $sock-seqpacket,
    $somaxconn,

    posix-accept,               // conflicts with accept:sockets. FIXME
    bind,
    connect,
    listen,
    recv,
    send,
    socket;

/* Unimplemented POSIX calls:
    accept4()
    close()
    fcntl()
    freeaddrinfo()
    getaddrinfo()
    getnameinfo()
    getpeername()
    getsockname()
    getsockopt()
    poll()
    ppoll()
    pselect()
    read()
    recvfrom()
    recvmsg()
    select()
    sendmsg()
    sendto()
    setsockopt()
    shutdown()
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
  use socket-addresses, export: all;
  create
    <socket>,                   // abstract
    <client-socket>,
    <server-socket>,
    <tcp-client-socket>,
    <tcp-server-socket>,
    <udp-client-socket>,
    <udp-server-socket>,

    socket-address,
    socket-descriptor,

    accept,

    // Non-streaming read/write
    <bytes>,
    read-bytes,
    write-bytes,

    <socket-error>,
    <invalid-ip-address>;
end module sockets;

define module sockets-impl
  use socket-addresses;
  use posix-sockets,
    rename: { accept => %accept };
  use sockets;

  use c-ffi;
  use common-dylan;
  use format-out;               // temp
  use operating-system;
  use print;
  use streams;
  use strings;
  use uncommon-utils;

  // For the test suite
  export
    <sockaddr-in>,
    <sockaddr-in6>;
end module;
