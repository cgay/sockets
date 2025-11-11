Module: dylan-user

define library low-level-echo-client
  use common-dylan;
  use io;
  use sockets;
  use uncommon-dylan;
end library;

define module low-level-echo-client
  use common-dylan;
  use format-out;
  use posix-sockets;
  use standard-io;
  use streams;
  use uncommon-utils;
end module;
