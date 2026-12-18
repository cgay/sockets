Module: threaded-echo-server

// This example demonstrates a server that spawns a thread per connection.

define function main ()
  let args = application-arguments();
  if (~member?(args.size, #[1, 2]))
    format-out("""
               Usage: %s address [port]

               Address may be a host name, an IP address, or a unix socket pathname.
               If port is not supplied one will be chosen automatically.

               """, application-name());
    exit-application(2);
  end;
  let address = args[0];
  let port = iff(args.size > 1,
                 string-to-integer(args[1]),
                 0);
  let addr = make(<socket-address>, string: address);
  let sock = #f;
  block ()
    // TODO: make this work for unix sockets
    sock := make(<tcp-server-socket>,
                 address: addr,
                 port: port);   // ignored for unix sockets
    while (#t)
      let (peer-socket, peer-addr, peer-port) = accept(sock);
      let peer-id = host-port-string(peer-addr, peer-port);
      format-out("New connection from %s\n", peer-id);
      force-out();
      make(<thread>,
           function: curry(peer-top-level, peer-socket, peer-id));
    end;
  cleanup
    sock & close(sock);
  end;
end function;

define function peer-top-level
    (peer-socket :: <tcp-client-socket>, peer-id :: <string>)
  block ()
    iterate loop ()
      let nbytes = receive-bytes(peer-socket);
      if (nbytes > 0)
        format-out("echoing %d bytes from %s\n", nbytes, peer-id);
        force-out();
        let buf = peer-socket.socket-input-buffer;
        send-bytes(peer-socket, buf.buffer-data,
                   start: buf.buffer-bpos, end: buf.buffer-epos);
        buf.buffer-bpos := buf.buffer-epos; // consume the echoed data
        loop();
      end;
    end;
  cleanup
    close(peer-socket);
  exception (err :: <socket-error>)
    close(peer-socket, abort?: #t); // close without flushing buffers
  end;
end function;

main()
