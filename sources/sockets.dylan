Module: sockets-impl
Synopsis: Platform-independent sockets APIs


define generic socket-address    (sock :: <socket>)    => (address :: <socket-address>);
define generic socket-descriptor (sock :: <socket>)    => (desc :: <uint>);
define generic socket-port (sock :: <ip-socket-mixin>) => (port :: <port>);

// Given a socket class return the platform-specific implementation class.
define generic platform-socket-class
    (abstract-class :: subclass(<socket>))
 => (concrete-class :: <class>);

define generic client-socket-class
    (sock :: <server-socket>)
 => (class :: subclass(<client-socket>));

define open abstract class <socket> (<closable-object>)
  // Both Unix and Winsock2 use integer socket descriptors so we'll consider this
  // universal to all sockets.
  constant slot socket-descriptor :: <uint>,
    required-init-keyword: descriptor:;
  constant slot socket-address :: <socket-address>,
    required-init-keyword: address:;
end class;

define abstract class <ip-socket-mixin> (<object>)
  slot socket-port :: <port>, required-init-keyword: port:;
end class;

define method initialize
    (sock :: <ip-socket-mixin>, #key address :: <socket-address>, port :: <port>) => ()
  next-method();
  if (port == 0)
    let (_, port) = host-and-port(sock);
    sock.socket-port := port;
  end;
end method;

define constant <socket-designator>
  = type-union(<socket>, <uint>);

// TODO: The only reason we distinguish client and server sockets is to limit which
// functions apply to them. If we didn't do that you could call `accept` on a "client
// socket". What would that mean?  Would you just get a nice error? Maybe it's worth
// simplifying the class hierarchy.

// Client sockets are for initiating a connection to a service and also are returned from
// calls to `accept`. (We'll see if a separate <peer-socket> is useful for the latter.)
define abstract class <client-socket> (<socket>)
end class;

define abstract class <server-socket> (<socket>)
end class;

define generic accept
    (sock :: <server-socket>, #key)
 => (sock :: <client-socket>, peer-addr :: <socket-address>, peer-port :: <port>);

// Write the `bytes` between `start` and `end` directly to the socket without using
// streams.  If `address` and `port` are provided (e.g. for UDP) then the `sendto` system
// call is used instead of `send`.  Signals <socket-error> if the write fails.
define generic write-bytes
    (sock :: <socket-designator>, bytes :: <bytes>, #key start, end: epos, address, port)
 => ();

define method write-bytes
    (sock :: <socket>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size, address, port)
 => ()
  write-bytes(sock.socket-descriptor, bytes,
              start: start, end: epos, address: address, port: port)
end method;

// Read data into `buffer` starting at index `start`.  Behavior differs for UDP and TCP
// sockets.
//   TCP: If `end` is provided, data is read into `buffer` until `end - start`
//        bytes have been read or the connection is closed. If `end` is not
//        provided the method returns as soon as the first chunk of data becomes
//        available from the OS. The returned address and port are both #f.
//   UDP: Because there is no connection only one system call to read data is
//        performed.  If `end` is provided it simply limits the maximum amount of
//        data that can be read into buffer.  The returned address and port are
//        non #f.
// Signals <socket-error> if any read fails.
define generic read-bytes
    (sock :: <socket-designator>, buffer :: <bytes>, #key start, end: epos)
 => (nbytes :: <uint>, peer-address :: <socket-address?>, peer-port :: <port?>);

define method read-bytes
    (sock :: <socket>, buffer :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint?>)
 => (nbytes :: <uint>, peer-address :: <socket-address?>, peer-port :: <port?>)
  read-bytes(sock.socket-descriptor, buffer, start: start, end: epos)
end method;

define generic socket-option
    (sock :: <socket-designator>, option :: <socket-option>)
 => (value);

define generic socket-option-setter
    (new-value, sock :: <socket-designator>, option :: <socket-option>)
 => (new-value);

define method socket-option
    (sock :: <socket>, option :: <socket-option>) => (value)
  socket-option(sock.socket-descriptor, option)
end method;

define method socket-option-setter
    (new-value, sock :: <socket>, option :: <socket-option>)
 => (new-value)
  socket-option(sock.socket-descriptor, option) := new-value
end method;
