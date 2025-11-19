Module: threaded-echo-client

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
    iterate loop ()
      let line = read-line(*standard-input*, on-end-of-stream: ".");
      format-out("Got a line (length %d)\n", line.size); force-out();
      unless (line = ".")
        let n = line.size;
        format-out("Sending %d bytes %c...%c\n", line.size, n > 0 & line.first, n > 1 & line.last); force-out();
        write-bytes(sock, line);
        let response = read-bytes(sock);
        format-out("Received %=\n", response); force-out();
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

main()
