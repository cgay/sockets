Module: low-level-echo-client


define function main ()
  let args = application-arguments();
  if (args.size ~== 2)
    error("usage: echo-client HOST-OR-ADDRESS PORT");
  end;
  let host = args[0];
  let port = string-to-integer(args[1]);
  // TODO: resolve host and try all addresses.  This will be wrong if a host name is
  // supplied and the address chosen is IPv6.
  let address-family
    = if (member?(':', host))
        $af-inet6
      else
        $af-inet
      end;
  let sock-fd = socket(address-family, $sock-stream, 0);
  let server-address = make(<socket-address>,
                            ip-address: host,
                            port: port);
  connect(sock-fd, server-address);
  format-out("Connected to %s\n", server-address);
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
