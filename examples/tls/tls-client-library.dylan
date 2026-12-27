Module: dylan-user

define library tls-client
  use common-dylan;
  use io;
  use sockets;
  use tls-sockets;
end library;

define module tls-client
  use common-dylan;
  use format-out;
  use sockets;
  use streams;
  use tls-sockets;
end module;
