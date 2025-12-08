Module: sockets-impl


// --------------------------------------------------------------------------------
// TCP server sockets

define abstract class <tcp-server-socket> (<ip-socket-mixin>, <server-socket>) end;

define method make
    (class == <tcp-server-socket>, #rest initargs, #key address)
 => (sock :: <tcp-server-socket>)
  apply(make,
        platform-socket-class(class),
        address: as(<socket-address>, address), // convert strings
        initargs)
end method;

define method client-socket-class
    (sock :: <tcp-server-socket>) => (class == <tcp-client-socket>)
  <tcp-client-socket>
end method;

define method accept
    (sock :: <tcp-server-socket>, #key)
 => (sock :: <tcp-client-socket>, peer-addr :: <socket-address>, peer-port :: <port>)
  let (peer-sd, peer-addr, peer-port) = posix-accept(sock.socket-descriptor);
  values(make(client-socket-class(sock),
              // Providing a descriptor signals to the `make` method that this is accept
              // making the socket.
              descriptor: peer-sd,
              address: peer-addr,
              port: peer-port),
         peer-addr,
         peer-port)
end method;

// --------------------------------------------------------------------------------
// TCP client sockets

define abstract class <tcp-client-socket> (<ip-socket-mixin>, <client-socket>)
end class;

define method make
    (class == <tcp-client-socket>, #rest initargs, #key address)
 => (sock :: <tcp-client-socket>)
  apply(make,
        platform-socket-class(class),
        address: as(<socket-address>, address), // convert strings
        initargs)
end method;

define method close (sock :: <tcp-client-socket>, #key abort? :: <boolean>) => ()
  unless (abort?)
    // TODO: Can/should we turn off the SO_LINGER option before closing to avoid pushing
    // untransmitted data. Check what OD does. i.e., is abort? just about stream buffers?
  end;
  next-method()
end method;
