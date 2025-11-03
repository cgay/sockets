Module: sockets-impl
Synopsis: Platform-independent sockets APIs


define generic platform-socket-class
  (abstract-class :: subclass(<socket>)) => (concrete-class :: <class>);

define generic local-address  (sock :: <socket>)        => (addr :: <socket-address>);
define generic remote-address (sock :: <client-socket>) => (addr :: <socket-address>);

define abstract class <socket> (<object>)
end class;

define abstract class <client-socket> (<socket>)
end class;

define abstract class <server-socket> (<socket>)
end class;
