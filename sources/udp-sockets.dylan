Module: sockets-impl


// --------------------------------------------------------------------------------
// UDP server sockets

define class <udp-server-socket> (<server-socket>)
end class;

define method make
    (class == <udp-server-socket>, #rest initargs, #key) => (sock :: <udp-server-socket>)
  apply(next-method,
        platform-socket-class(class),
        initargs)
end method;

define method client-socket-class
    (sock :: <udp-server-socket>) => (class == <udp-client-socket>)
  <udp-client-socket>
end method;

// --------------------------------------------------------------------------------
// UDP client sockets

define class <udp-client-socket> (<client-socket>)
end class;
