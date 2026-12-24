Module: dylan-user

define library polling-echo-client
  use common-dylan;
  use io;
  use sockets;
  use uncommon-dylan;
end library;

define module polling-echo-client
  use common-dylan;
  use format-out;
  use sockets;
  use standard-io;
  use streams;
  use uncommon-utils;
end module;
