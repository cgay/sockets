Module: dylan-user

define library sockets-test-suite
  use c-ffi;
  use common-dylan;
  use io;
  use testworks;
  use uncommon-dylan;

  use sockets;

  export
    sockets-test-suite;
end library;

define module sockets-test-suite
  use byte-vector;
  use c-ffi;
  use common-dylan;
  use format;
  use streams;
  use testworks;
  use uncommon-utils;

  use posix-sockets;
  use sockets;

  export
    <mock-socket>;
end module;
