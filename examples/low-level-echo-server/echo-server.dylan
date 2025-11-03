Module: low-level-echo-server


define function main ()
  let args = application-arguments();
  if (args.size ~== 2)
    error("usage: echo-server HOST-OR-ADDRESS PORT");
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
  let server-fd = socket(address-family, $sock-stream, 0);
  let local-address = make(<socket-address>,
                           ip-address: host,
                           port: port);
  bind(server-fd, local-address);
  listen(server-fd, backlog: 10);
  let (peer-fd, peer-address) = accept(server-fd);
  format-out("Connection accepted from %s\n", peer-address);
  force-out();
  // TODO: start a thread per connection
  let buffer = make(<byte-string>, size: 16384);
  iterate loop ()
    let nbytes = recv(peer-fd, buffer);
    if (nbytes > 0)
      send(peer-fd, buffer, end: nbytes);
      loop();
    end;
  end;
end function;

main()
