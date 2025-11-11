Module: low-level-echo-server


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
  let server-fd = socket(addr.address-family, $sock-stream, $af-unspec);
  bind(server-fd, addr);
  listen(server-fd, backlog: 10);
  format-out("Waiting for connections on %s\n", host-port-string(addr));
  force-out();
  let (peer-fd, peer-addr) = posix-accept(server-fd);
  format-out("Connection accepted from %s.\n", host-port-string(peer-addr));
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
