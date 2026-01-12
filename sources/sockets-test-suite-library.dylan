Module: dylan-user

define library sockets-test-suite
  use c-ffi;
  use common-dylan;
  use testworks;
  use uncommon-dylan;

  use sockets;
end library;

define module sockets-test-suite
  use byte-vector;
  use c-ffi;
  use common-dylan;
  use testworks;
  use uncommon-utils;

  use posix-sockets;
  use sockets;
end module;
