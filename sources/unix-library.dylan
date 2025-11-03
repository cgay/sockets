Module: dylan-user

define library sockets
  use c-ffi;
  use common-dylan;
  use io;
  use uncommon-dylan;

  export
    sockets,                    // High level API
    posix-sockets,              // Low level POSIX API.
    sockets-impl;
end library;

define module socket-addresses
  create
    <socket-address>,
    <ipv4-socket-address>,
    <ipv6-socket-address>,
    socket-address-ip-address,
    socket-address-port,
    socket-address-host,
    socket-address-string;
end module;

// Low-level POSIX socket interface. This provides a slightly higher-level API than
// direct C-FFI calls in that there is no need to handle sockaddr structs directly.
// Instead it accepts and returns presentation addresses (i.e., strings).
define module posix-sockets
  use socket-addresses, export: all;

  create
    $af-inet, $af-inet6,
    $sock-stream, $sock-dgram, $sock-raw, $sock-seqpacket,
    $protocol-unspecified,
    $somaxconn,

    accept,
    bind,
    connect,
    listen,
    recv,
    recvfrom,
    send,
    socket;

/*
    accept()
    accept4()
    bind()
    close()
    connect()
    fcntl()
    freeaddrinfo()
    getaddrinfo()
    getnameinfo()
    getpeername()
    getsockname()
    getsockopt()
    listen()
    poll()
    ppoll()
    pselect()
    read()
    recv()
    recvfrom()
    recvmsg()
    select()
    send()
    sendmsg()
    sendto()
    setsockopt()
    shutdown()
    sockatmark()
    socket()
    socketpair()
    write()
*/
end module;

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

    <socket-error>,
    <invalid-ip-address>,

    local-host,
    local-port,
    remote-host,
    remote-port;
end module;

define module sockets-impl
  use socket-addresses;
  use posix-sockets;
  use sockets;

  use c-ffi;
  use common-dylan;
  use format-out;               // temp
  use print;
  use streams;
  use uncommon-utils;

  // For the test suite
  export
    <sockaddr-in>,
    <sockaddr-in6>;
end module;
