Module: echo-test

/*
TODO: parameterize these variables so that we can compare:

1. $sock-stream vs $sock-dgram
2. Buffer size -- Max IP packet size seems ideal for throughput? For IPv4
   it seems to be somewhere just below 1500 bytes. For IPv6 (without special
   options) somewhere around 64KiB.
3. Nagle algorithm on or off.
*/

// Is it better to make a single server implementation and vary the client only, or vary
// both the server and client based on the test parameters?  For now we'll just vary the
// client and give the server a large buffer.

define variable *port* = 20202;
define variable *buffer-size* = 1025;
//define variable *sock-type* = $sock-stream;
define variable *iterations* = 50_000;

// Which client to test; may be given as the first command-line argument:
//   od         - the Open Dylan network library
//   stream     - <socket-stream>
//   low-level  - send-bytes and receive-bytes
define variable *client* :: <string> = "od";

define function main
    (name :: <string>, arguments :: <vector>)
  if (arguments.size > 0)
    *client* := arguments[0];
  end;
  let test-client = select (*client* by \=)
                      "od"        => test-od-echo-client;
                      "stream"    => test-stream-echo-client;
                      "low-level" => test-low-level-echo-client;
                      otherwise   =>
                        format-err("Usage: %s [od | stream | low-level]\n", name);
                        force-err();
                        exit-application(2);
                    end;
  // This doesn't return until the server socket is listening so there should be no race
  // condition.
  let listen-addr = make(<socket-address>, string: "0.0.0.0");
  let server-thread = start-echo-server(listen-addr, *port*);
  test-client();
  format-out("Waiting for server thread to exit...\n");
  join-thread(server-thread);
end function;

define function test-od-echo-client ()
  net/start-sockets();
  let client-socket = make(net/<tcp-socket>, host: "127.0.0.1", port: *port*);
  format-out("Connected to %s port: %d\n",
             client-socket.net/remote-host.net/host-name,
             client-socket.net/remote-port);
  let send-buffer = make(<byte-string>, size: *buffer-size*, fill: '.');
  let recv-buffer = make(<byte-string>, size: *buffer-size*, fill: ' ');
  let xfer-bytes = 0;
  // The profiling macro is a bit weird, requiring these exact names.
  profiling (cpu-time-seconds, cpu-time-microseconds, allocation)
    for (i from 1 to *iterations*)
      //format-out("c"); force-out();
      write(client-socket, send-buffer);
      let n = read-into!(client-socket, *buffer-size*, recv-buffer, on-end-of-stream: #f);
      n & inc!(xfer-bytes, n);
    end;
  results
    format-out("\nEchoed %d bytes in %d.%06d seconds, allocating %d bytes\n",
               xfer-bytes, cpu-time-seconds, cpu-time-microseconds, allocation);
  end;
  close(client-socket);
end function;

// Other than making the stream this is the same as test-od-echo-client.
define function test-stream-echo-client ()
  let client-socket = make(<tcp-client-socket>, address: "127.0.0.1", port: *port*);
  let stream = make(<socket-stream>, socket: client-socket);
  format-out("Connected to %s\n",
             host-port-string(client-socket.socket-address, *port*));
  force-out();
  let send-buffer = make(<byte-string>, size: *buffer-size*, fill: '.');
  let recv-buffer = make(<byte-string>, size: *buffer-size*, fill: ' ');
  let xfer-bytes = 0;
  // The profiling macro is a bit weird, requiring these exact names.
  profiling (cpu-time-seconds, cpu-time-microseconds, allocation)
    for (i from 1 to *iterations*)
      write(stream, send-buffer);
      // Reading sends the buffered output first.
      let n = read-into!(stream, *buffer-size*, recv-buffer, on-end-of-stream: #f);
      n & inc!(xfer-bytes, n);
    end;
  results
    format-out("\nEchoed %d bytes in %d.%06d seconds, allocating %d bytes\n",
               xfer-bytes, cpu-time-seconds, cpu-time-microseconds, allocation);
  end;
  close(stream);                // also closes the socket
end function;

define function test-low-level-echo-client ()
  let client-addr = make(<socket-address>, string: "127.0.0.1");
  let client-socket = make(<tcp-client-socket>,
                           address: client-addr,
                           port: *port*);
  format-out("Connected to %s\n", host-port-string(client-addr, *port*));
  force-out();
  let send-buffer = make(<byte-string>, size: *buffer-size*, fill: '.');
  let xfer-bytes = 0;
  // The profiling macro is a bit weird, requiring these exact names.
  profiling (cpu-time-seconds, cpu-time-microseconds, allocation)
    for (i from 1 to *iterations*)
      //format-out("c"); force-out();
      send-bytes(client-socket, send-buffer);
      inc!(xfer-bytes, receive-bytes(client-socket));
      let buf = client-socket.socket-input-buffer;
      buf.buffer-bpos := buf.buffer-epos; // consume the echoed data
    end;
  results
    format-out("\nEchoed %d bytes in %d.%06d seconds, allocating %d bytes\n",
               xfer-bytes, cpu-time-seconds, cpu-time-microseconds, allocation);
  end;
  close(client-socket);
end function;

define function start-echo-server
    (listen-addr, port) => (thread :: <thread>)
  let sock = make(<tcp-server-socket>,
                  address: listen-addr,
                  port: port);
  local
    method server-top-level ()
      block ()
        // We only ever accept one connection.
        let (peer, peer-addr, peer-port) = accept(sock);
        // An echo may be sent in two parts, if it was received in two parts because of
        // the space available in the buffer. Without this option the second part isn't
        // sent until the client's (delayed) ACK of the first, about 40ms later.
        socket-option(peer, $tcp-nodelay) := 1;
        format-out("Connection from %s\n", host-port-string(peer-addr, peer-port));
        force-out();
        iterate loop ()
          //format-out("s"); force-out();
          let n = receive-bytes(peer);
          if (n > 0)
            let buf = peer.socket-input-buffer;
            send-bytes(peer, buf.buffer-data,
                       start: buf.buffer-bpos, end: buf.buffer-epos);
            buf.buffer-bpos := buf.buffer-epos; // consume the echoed data
            loop();
          end;
        end iterate;
      cleanup
        format-out("Server exiting\n");
        force-out();
      exception (err :: <error>)
        format-err("Server died with %s\n", err);
        force-err();
      end block;
    end method;
  make(<thread>, function: server-top-level);
end function;

main(application-name(), application-arguments());
