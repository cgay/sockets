Module: sockets-impl


// --------------------------------------------------------------------------------
// TCP server sockets

define abstract class <tcp-server-socket> (<ip-socket-mixin>, <server-socket>) end;

define method make
    (class == <tcp-server-socket>, #rest initargs, #key)
 => (sock :: <tcp-server-socket>)
  apply(make, platform-socket-class(class), initargs)
end method;

define method initialize
    (sock :: <tcp-server-socket>, #key) => ()
  next-method();
  socket-option(sock, $so-reuseaddr) := 1;
  // Set SO_LINGER also?
end method;

define method client-socket-class
    (sock :: <tcp-server-socket>) => (class == <tcp-client-socket>)
  <tcp-client-socket>
end method;

define method accept
    (sock :: <tcp-server-socket>, #key timeout :: <timeout> = sock.socket-timeout)
 => (sock :: <tcp-client-socket>, peer-addr :: <socket-address>, peer-port :: <port>)
  let (peer-sd, peer-addr, peer-port)
    = posix-accept(socket-descriptor(sock), timeout: timeout);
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

define abstract class <tcp-client-socket> (<ip-socket-mixin>, <client-socket>) end;

define method make
    (class == <tcp-client-socket>, #rest initargs, #key)
 => (sock :: <tcp-client-socket>)
  apply(make, platform-socket-class(class), initargs)
end method;

define method initialize
    (sock :: <tcp-client-socket>, #key) => ()
  next-method();
  socket-option(sock, $so-reuseaddr) := 1;
  // Set SO_LINGER also?
end method;

define method close (sock :: <tcp-client-socket>, #key abort? :: <boolean>) => ()
  unless (abort?)
    // TODO: Can/should we turn off the SO_LINGER option before closing to avoid pushing
    // untransmitted data. Check what OD does. i.e., is abort? just about stream buffers?
  end;
  next-method()
end method;
