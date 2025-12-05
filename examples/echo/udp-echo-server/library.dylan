Module: dylan-user

define library udp-echo-server
  use io;
  use sockets;
  use uncommon-dylan;
end library;

define module udp-echo-server
  use format-out;
  use sockets;
  use streams;
  use threads;
  use uncommon-dylan;
  use uncommon-utils;
end module;
