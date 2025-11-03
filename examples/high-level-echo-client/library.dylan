Module:       dylan-user
Copyright:    Original Code is Copyright (c) 1995-2004 Functional Objects, Inc.
              All rights reserved.
License:      See License.txt in this distribution for details.
Warranty:     Distributed WITHOUT WARRANTY OF ANY KIND

define library echo-client
  use common-dylan;
  use io;
  use sockets;

  export
    echo-client;
end library;

define module echo-client
  use common-dylan;
  use streams;
  use standard-io;
  use format-out;
  use sockets;
end module;
