Module: sockets-impl


// --------------------------------------------------------------------------------
// TCP server sockets

define abstract class <tcp-server-socket> (<socket-stream-mixin>, <server-socket>)
end class;

define method make
    (class == <tcp-server-socket>, #rest initargs, #key) => (sock :: <tcp-server-socket>)
  let c = platform-socket-class(class);
  format-out("make(<tcp-server-socket> %s)\n", initargs); force-out();
  apply(next-method,
        platform-socket-class(class),
        initargs)
end method;

define method client-socket-class
    (sock :: <tcp-server-socket>) => (class == <tcp-client-socket>)
  <tcp-client-socket>
end method;

define method accept
    (sock :: <tcp-server-socket>, #key)
 => (sock :: <tcp-client-socket>, peer-addr :: <socket-address>)
  let (peer-sd, peer-addr) = posix-accept(sock.socket-descriptor);
  make(client-socket-class(sock),
       descriptor: peer-sd,
       address: peer-addr)
end method;

// --------------------------------------------------------------------------------
// TCP client sockets

define abstract class <tcp-client-socket> (<socket-stream-mixin>, <client-socket>)
end class;
