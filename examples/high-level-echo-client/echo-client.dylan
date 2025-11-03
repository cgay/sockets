Module:       echo-client
Synopsis:     Simple echo client example sockets code
Copyright:    Original Code is Copyright (c) 1995-2004 Functional Objects, Inc.
              All rights reserved.
License:      See License.txt in this distribution for details.
Warranty:     Distributed WITHOUT WARRANTY OF ANY KIND


define constant $echo-port = 7;

// Open a connection to the echo server, then loop writing/reading lines.
define function echo-client () => ()
  let client-socket = #f;
  block()
    client-socket := make(<tcp-socket>, host: "127.0.0.1", port: $echo-port);
    let host = client-socket.remote-host.host-name;
    let port = client-socket.remote-port;
    format-out("Connected to echo server at %s port: %d\n", host, port);
    format-out("Type \".\" followed by return as the only characters on\n"
		 "a line to close the connection.\n");

    iterate loop (line = read-line(*standard-input*, on-end-of-stream: "."))
      unless (line = ".")
        write-line(client-socket, line);
        let response = read-line(client-socket, on-end-of-stream: #f);
        if (~response)
          error("server died unexpectedly");
        end;
        format-out("%s", line);
        force-out();
	loop(read-line(*standard-input*, on-end-of-stream: "."));
      end unless;
    end iterate;

  cleanup
    if (client-socket)
      close(client-socket);
      format-out("Connection closed.  Bye.\n");
    end;
  exception (err :: <socket-error>)
    format-err("Error: %s\n", err);
    // Close without flushing buffers.
    if (client-socket)
      close(client-socket, abort?: #t);
      format-err("Connection aborted.  Bye.\n");
    end;
  end block;
end function;

echo-client();
