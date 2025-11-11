Module: low-level-echo-client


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
  let sock-fd = socket(addr.address-family, $sock-stream, $af-unspec);
  connect(sock-fd, addr);
  format-out("Connected to %s\n", host-port-string(addr));
  force-out();
  let buffer = make(<byte-string>, size: 16384);
  iterate loop ()
    let input = read-line(*standard-input*, on-end-of-stream: #f);
    if (input)
      send(sock-fd, input);
      let nbytes = recv(sock-fd, buffer);
      let response = copy-sequence(buffer, end: nbytes);
      format-out("Received echo: %s\n", response);
      force-out();
      loop();
    end;
  end;
end function;

main()
