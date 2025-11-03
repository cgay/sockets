Module: dylan-user

define library sockets-test-suite
  use c-ffi;
  use common-dylan;
  use testworks;

  use sockets;
end library;

define module sockets-test-suite
  use c-ffi;
  use common-dylan;
  use testworks;

  use posix-sockets;
  use sockets;
  use sockets-impl;
end module;
