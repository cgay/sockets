Module: dylan-user

define library sockets-test-suite
  use c-ffi;
  use common-dylan;
  use io;
  use system;
  use testworks;
  use uncommon-dylan;

  use sockets;

  export
    sockets-test-suite;
end library;

define module sockets-test-suite
  use byte-storage;
  use byte-vector;
  use c-ffi;
  use common-dylan;
  use file-system;
  use format;
  use locators;
  use operating-system;
  use streams;
  use testworks;
  use threads;
  use uncommon-utils;

  use posix-sockets;
  use sockets;

  export
    <mock-socket>;
end module;
