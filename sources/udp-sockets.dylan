Module: sockets-impl


// --------------------------------------------------------------------------------
// UDP server sockets

define class <udp-server-socket> (<ip-socket-mixin>, <server-socket>) end;

define method make
    (class == <udp-server-socket>, #rest initargs, #key address)
 => (sock :: <udp-server-socket>)
  apply(make,
        platform-socket-class(class),
        address: as(<socket-address>, address), // convert strings
        initargs)
end method;

// When port is 0 bind() allocates a free port for us but we need to store it back into
// sock so it can be accessed by the creator of the socket.  For this method to work it's
// important that bind() is called in the `make` method of the implementation class.
define method initialize (sock :: <udp-server-socket>, #key) => ()
  next-method();
  if (sock.socket-port == 0)
    sock.socket-port := %socket-port(sock);
  end;
end method;

define method client-socket-class
    (sock :: <udp-server-socket>) => (class == <udp-client-socket>)
  <udp-client-socket>
end method;

// --------------------------------------------------------------------------------
// UDP client sockets

define class <udp-client-socket> (<ip-socket-mixin>, <client-socket>) end;
