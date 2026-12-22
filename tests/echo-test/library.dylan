Module: dylan-user

// This library test functionality and throughput of sockets code in its various forms.
// The functionality testing is mostly useful during development and should be replaced
// by real unit tests eventually.  The throughput testing is mainly to determine the
// overhead fo the streaming sockets code, both in Open Dylan and in this sockets
// library.

define library echo-test
  use common-dylan;
  use io;
  use network,
    rename: { sockets => net/sockets };
  use sockets;
  use uncommon-dylan;
end library;

define module echo-test
  use common-dylan;
  use format,
    import: { format-to-string };
  use format-out;
  use net/sockets,
    prefix: "net/";
  use sockets;
  use streams,
    import: { read-into!, write };
  use threads;
  use uncommon-utils;
end module;
