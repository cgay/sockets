Module: dylan-user

define library low-level-echo-server
  use common-dylan;
  use io, import: { format-out };
  use sockets;
  use uncommon-dylan;
end library;

define module low-level-echo-server
  use common-dylan;
  use format-out;
  use posix-sockets;
  use uncommon-utils;
end module;
