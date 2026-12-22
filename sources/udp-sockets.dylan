Module: sockets-impl


// --------------------------------------------------------------------------------
// UDP server sockets

// Notes:
// * UDP server sockets use `recvfrom` when reading from the peer so they can access the
//   peer address and port.
// * UDP server sockets share the socket descriptor with the peer, so we don't close the
//   server side.

// For datagrams over unix domain sockets see <unix-datagram-server-socket>.

define class <udp-server-socket> (<ip-socket-mixin>, <server-socket>) end;

define method make
    (class == <udp-server-socket>, #rest initargs, #key address)
 => (sock :: <udp-server-socket>)
  apply(make, platform-socket-class(class), initargs)
end method;

// --------------------------------------------------------------------------------
// UDP client sockets

define class <udp-client-socket> (<ip-socket-mixin>, <client-socket>) end;

define method make
    (class == <udp-client-socket>, #rest initargs, #key address)
 => (sock :: <udp-client-socket>)
  apply(make, platform-socket-class(class), initargs)
end method;
