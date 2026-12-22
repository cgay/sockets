Module: echo-test

// Usage: echo-test [client] [name=value ...]
//
// `client` says which client to test:
//   od         - the Open Dylan network library (the default)
//   stream     - <socket-stream>
//   low-level  - send-bytes and receive-bytes
//
// These values may be set in order to compare their effects:
//   protocol    - tcp (the default) or udp. Only the low-level client supports udp.
//   size        - Number of bytes in each message. The max IP packet size seems ideal for
//                 throughput? For IPv4 it seems to be somewhere just below 1500 bytes. For
//                 IPv6 (without special options) somewhere around 64KiB.
//   iterations  - Number of messages to send.
//   nagle       - on or off: whether the client uses the Nagle algorithm, which delays small
//                 sends. TCP only. The default is whatever the client normally does.
//   port        - The server's port.

// Is it better to make a single server implementation and vary the client only, or vary
// both the server and client based on the test parameters?  For now we'll just vary the
// client and give the server a large buffer.

define variable *client* :: <string> = "od";
define variable *protocol* :: <string> = "tcp";
define variable *buffer-size* :: <integer> = 1025;
define variable *iterations* :: <integer> = 50_000;
define variable *nagle* :: false-or(<string>) = #f;
define variable *port* :: <integer> = 20202;

// The largest UDP datagram for IPv4. It also fits in the largest <socket-buffer>.
define constant $max-buffer-size = 65507;

define function usage-error (name :: <string>, message :: <string>)
  format-err("Error: %s\n", message);
  format-err("Usage: %s [od | stream | low-level] [protocol=tcp|udp] [size=N]"
               " [iterations=N] [nagle=on|off] [port=N]\n",
             name);
  force-err();
  exit-application(2);
end function;

define function parse-arguments (name :: <string>, arguments :: <vector>) => ()
  local
    method one-of-strings (key, value, allowed)
      if (~member?(value, allowed, test: \=))
        usage-error(name, format-to-string("invalid value for %s: %=", key, value));
      end;
      value
    end,
    method integer-between (key, value, low, high)
      let n = string-to-integer(value, default: -1);
      if (n < low | n > high)
        usage-error(name, format-to-string("%s must be an integer from %d to %d, not %=",
                                           key, low, high, value));
      end;
      n
    end;
  for (argument in arguments)
    let (key, value) = apply(values, split(argument, '=', count: 2));
    select (key by \=)
      "protocol" =>
        *protocol* := one-of-strings(key, value, #["tcp", "udp"]);
      "size" =>
        *buffer-size* := integer-between(key, value | "", 1, $max-buffer-size);
      "iterations" =>
        *iterations* := integer-between(key, value | "", 1, 1_000_000_000);
      "nagle" =>
        *nagle* := one-of-strings(key, value, #["on", "off"]);
      "port" =>
        *port* := integer-between(key, value | "", 1, 65535);
      otherwise =>
        *client* := one-of-strings("client", argument, #["od", "stream", "low-level"]);
    end;
  end;
  if (*protocol* = "udp" & *client* ~= "low-level")
    usage-error(name, "only the low-level client supports udp");
  end;
  if (*protocol* = "udp" & *nagle*)
    usage-error(name, "nagle only applies to tcp");
  end;
end function;

// Turn the Nagle algorithm on or off if that was requested.
define function set-nagle (sock :: <tcp-client-socket>) => ()
  if (*nagle*)
    socket-option(sock, $tcp-nodelay) := iff(*nagle* = "on", 0, 1);
  end;
end function;

define function main
    (name :: <string>, arguments :: <vector>)
  parse-arguments(name, arguments);
  let test-client = select (*client* by \=)
                      "od"        => test-od-echo-client;
                      "stream"    => test-stream-echo-client;
                      "low-level" => test-low-level-echo-client;
                    end;
  format-out("client=%s protocol=%s size=%d iterations=%d nagle=%s\n",
             *client*, *protocol*, *buffer-size*, *iterations*, *nagle* | "default");
  force-out();
  // This doesn't return until the server socket is listening so there should be no race
  // condition.
  let listen-addr = make(<socket-address>, string: "0.0.0.0");
  let start-server = iff(*protocol* = "udp", start-udp-echo-server, start-echo-server);
  let server-thread = start-server(listen-addr, *port*);
  test-client();
  format-out("Waiting for server thread to exit...\n");
  join-thread(server-thread);
end function;

define function test-od-echo-client ()
  net/start-sockets();
  let client-socket = make(net/<tcp-socket>, host: "127.0.0.1", port: *port*,
                           no-delay?: *nagle* = "off");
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
  set-nagle(client-socket);     // <socket-stream> turns it off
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
  let udp? = *protocol* = "udp";
  let client-socket = make(iff(udp?, <udp-client-socket>, <tcp-client-socket>),
                           address: client-addr,
                           port: *port*,
                           timeout: 10);
  if (~udp?)
    set-nagle(client-socket);
  end;
  format-out("Connected to %s\n", host-port-string(client-addr, *port*));
  force-out();
  let send-buffer = make(<byte-string>, size: *buffer-size*, fill: '.');
  let xfer-bytes = 0;
  // The profiling macro is a bit weird, requiring these exact names.
  profiling (cpu-time-seconds, cpu-time-microseconds, allocation)
    for (i from 1 to *iterations*)
      //format-out("c"); force-out();
      send-bytes(client-socket, send-buffer);
      inc!(xfer-bytes, receive-bytes(client-socket, count: *buffer-size*));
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

define function start-udp-echo-server
    (listen-addr, port) => (thread :: <thread>)
  let sock = make(<udp-server-socket>, address: listen-addr, port: port, timeout: 10);
  local
    method server-top-level ()
      block ()
        // There is no end of input, so the number of messages must be known.
        for (i from 1 to *iterations*)
          let (n, peer-addr, peer-port) = receive-bytes(sock, count: *buffer-size*);
          let buf = sock.socket-input-buffer;
          send-bytes(sock, buf.buffer-data,
                     start: buf.buffer-bpos, end: buf.buffer-epos,
                     address: peer-addr, port: peer-port);
          buf.buffer-bpos := buf.buffer-epos; // consume the echoed data
        end;
      cleanup
        close(sock);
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
