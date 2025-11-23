Module: threaded-echo-client

// This implementation of the echo client uses threads to avoid the buffering deadlock
// described in low-level-echo-client.dylan.  See polling-echo-client.dylan for what is
// probably a better solution.

// The main thread reads lines from stdin and writes to the socket while a separate
// thread reads from the socket and writes to stdout.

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
  let port = iff(args.size > 1,
                 string-to-integer(args[1]),
                 0);
  let addr = make(<socket-address>, string: args[0]);
  let sock = #f;
  block()
    // TODO: client-socket-class-for(addr, $tcp)
    sock := make(<tcp-client-socket>,
                 address: addr,
                 port: port);   // ignored for unix sockets
    format-out("Connected to %s\n", host-port-string(addr, port));
    format-out("""Enter "." to quit.\n""");
    force-out();
    make(<thread>,
         function: curry(reader-top-level, sock));
    iterate loop ()
      let line = read-line(*standard-input*, on-end-of-stream: ".");
      unless (line = ".")
        let n = line.size;
        format-out("Sending %d bytes.\n", line.size); force-out();
        write-bytes(sock, line);
        loop();
      end;
    end iterate;
  cleanup
    if (sock)
      close(sock);
      format-out("Bye.\n");
    end;
  exception (err :: <socket-error>)
    format-err("Error: %s\n", err);
    if (sock)
      close(sock, abort?: #t);
    end;
  end block;
end function;

define function reader-top-level (sock :: <client-socket>)
  let buffer-size = 300;        // O(one line)
  let buffer = make(<byte-string>, size: buffer-size);
  while (#t)
    let nbytes = read-bytes(sock, buffer);
    format-out("Received %s\n", copy-seq(buffer, end: nbytes));
    force-out();
  end;
end function;

main()
