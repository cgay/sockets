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

// Ask the OS what port the socket is using.
define method %socket-port
    (sock :: <socket>) => (port :: false-or(<port>))
  %socket-port(sock.socket-descriptor) // platform specific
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

// Part of the "mid-level API", write bytes directly to the socket without using streams.
define generic write-bytes
    (sock :: <socket-designator>, bytes :: <bytes>, #key start, end: _end)
 => ();

define method write-bytes
    (sock :: <socket>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size)
 => ()
  write-bytes(sock.socket-descriptor, bytes, start: start, end: epos)
end method;

// Read bytes into `buffer`.  If `start` and/or `end` are provided they limit the part of
// the buffer that is used. If `fill-buffer?` is true, data is read into `buffer` until
// it is full or the connection is closed.
define generic read-bytes
    (sock :: <socket-designator>, buffer :: <bytes>, #key start, end: _end, fill-buffer?)
 => (nbytes :: <uint>);

define method read-bytes
    (sock :: <socket>, buffer :: <bytes>,
     #key start: bpos :: <uint> = 0, end: epos :: <uint> = buffer.size,
          fill-buffer? :: <boolean>)
 => (nbytes :: <uint>)
  read-bytes(sock.socket-descriptor, buffer,
             start: bpos, end: epos, fill-buffer?: fill-buffer?)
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
