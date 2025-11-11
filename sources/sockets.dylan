Module: sockets-impl
Synopsis: Platform-independent sockets APIs


define generic socket-address    (sock :: <socket>) => (address :: <socket-address>);
define generic socket-descriptor (sock :: <socket>) => (desc :: <uint>);


// Platform-specific files implement this method for <tcp-client-socket>,
// <tcp-server-socket>, <udp-client-socket>, and <udp-server-socket>.
define generic platform-socket-class
    (abstract-class :: subclass(<socket>))
 => (concrete-class :: <class>);

define generic client-socket-class
    (sock :: <server-socket>)
 => (class :: subclass(<client-socket>));

define open abstract class <socket> (<object>)
  // Both Unix and Winsock2 use integer socket descriptors so we'll consider this
  // universal to all sockets.
  constant slot socket-descriptor :: <uint>,
    required-init-keyword: descriptor:;
  constant slot socket-address :: <socket-address>,
    required-init-keyword: address:;
end class;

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
 => (sock :: <client-socket>, peer-addr :: <socket-address>);
