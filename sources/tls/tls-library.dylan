Module: dylan-user

define library tls-sockets
  use c-ffi;
  use common-dylan;
  use io;
  use sockets;
  use uncommon-dylan;

  export
    tls-sockets;
end library;

define module tls-sockets
  create
    <tls-context>,
      <tls-client-context>,
      <tls-server-context>,
    add-server-name,

    <tls-socket>,
      tls-protocol,
      tls-server-name,
      tls-version,
    start-tls,

    <tls-error>,
      <tls-certificate-error>,
      <tls-truncation-error>;
end module;

define module tls-sockets-impl
  use tls-sockets;

  use byte-storage;
  use byte-vector;
  use c-ffi;
  use common-dylan;
  use posix-sockets,
    import: { c-errno };
  use socket-extensions;
  use sockets;
  use threads,
    import: { <simple-lock>, \with-lock };
  use uncommon-utils;
end module;
