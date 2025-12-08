Module: low-level-echo-server

// The purpose of this echo server implementation is to show the use of low level sockets
// interfaces: socket, bind, listen, posix-accept, write-bytes, and read-bytes.

// This implementation only handles a single client connection; see threaded-echo-server
// for a more complete server example.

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
  let addr = make(<socket-address>, string: args[0]);
  let port = iff(args.size > 1,
                 string-to-integer(args[1]),
                 0);
  let server-fd = socket(addr.address-family, $sock-stream, $af-unspec);
  bind(server-fd, addr, port);
  listen(server-fd, backlog: 10);
  let (actual-addr, actual-port) = host-and-port(server-fd);
  format-out("Waiting for connections on %s\n",
             host-port-string(actual-addr, actual-port));
  force-out();
  let (peer-fd, peer-addr, peer-port)
    = posix-accept(server-fd);
  let hostport = host-port-string(peer-addr, peer-port);
  format-out("Connection accepted from %s.\n", hostport);
  force-out();
  let buffer = make(<byte-string>, size: 16384);
  iterate loop ()
    let nbytes = read-bytes(peer-fd, buffer);
    if (nbytes > 0)
      format-out("Echoing %d bytes to %s.\n", nbytes, hostport);
      force-out();
      write-bytes(peer-fd, buffer, end: nbytes);
      loop();
    end;
  end;
  // We are relying on the OS to close the sockets when the process exits.
end function;

main()
