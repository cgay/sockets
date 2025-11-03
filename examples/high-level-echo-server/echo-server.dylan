Module:       echo-server
Synopsis:     Simple echo server example sockets code
Copyright:    Original Code is Copyright (c) 1995-2004 Functional Objects, Inc.
              All rights reserved.
License:      See License.txt in this distribution for details.
Warranty:     Distributed WITHOUT WARRANTY OF ANY KIND


define constant $echo-port = 7;

// Loop starting a responder in a new thread for each peer that connects.
define function echo-server () => ()
  let server-socket = #f;
  block ()
    server-socket := make(<tcp-server-socket>, port: $echo-port);
    while (#t)
      let peer-socket = accept(server-socket);
      make(<thread>, function: curry(echo-lines-from, peer-socket));
    end;
  cleanup
    server-socket & close(server-socket);
  end;
end function;

// Loop echoing lines read from the peer until the peer closes the socket.
define function echo-lines-from (peer-socket :: <tcp-socket>)
  let host = peer-socket.remote-host.host-name;
  let port = peer-socket.remote-port;
  block ()
    format-out("Responding to client at %s port: %d\n", host, port);
    iterate loop (line = read-line(peer-socket, on-end-of-stream: #f))
      if (line)
        format-out("Echoing: %s\n", line);
        write-line(peer-socket, line);
        loop(read-line(peer-socket, on-end-of-stream: #f));
      end;
    end;
  cleanup
    close(peer-socket);
    format-out("Connection to %s port: %d closed\n", host, port);
  exception (err :: <socket-error>)
    close(peer-socket, abort?: #t);
    format-out("Connection to %s port: %d aborted\n", host, port);
  end block;
end function;

echo-server();
