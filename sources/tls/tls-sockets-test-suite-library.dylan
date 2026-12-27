Module: dylan-user

define library tls-sockets-test-suite
  use common-dylan;
  use io;
  use sockets;
  use system;
  use testworks;

  use tls-sockets;
end library;

define module tls-sockets-test-suite
  use byte-vector,
    import: { <byte-vector> };
  use common-dylan;
  use file-system;
  use format;
  use locators;
  use sockets;
  use streams;
  use testworks;
  use threads;

  use tls-sockets;
end module;
