Module: dylan-user


define library high-level-echo-client
  use io;
  use sockets;
  use uncommon-dylan;
end library;

define module high-level-echo-client
  use format-out;
  use sockets;
  use standard-io;
  use streams;
  use uncommon-dylan;
  use uncommon-utils;
end module;
