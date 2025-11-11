Module: high-level-echo-client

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
  let addr = make(<socket-address>, string: args[0], port: port);
  let sock = #f;
  block()
    sock := make(<tcp-client-socket>, address: addr);
    format-out("Connected to %s\n", host-port-string(addr));
    format-out("Enter \".\" to quit.\n");
    force-out();
    iterate loop ()
      let line = read-line(*standard-input*, on-end-of-stream: ".");
      unless (line = ".")
        write-bytes(sock, line, flush?: #t);
        let response = read-bytes(sock);
        format-out("Received: %s\n", line); force-out();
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
