Module: high-level-echo-server

// Loop starting a responder in a new thread for each peer that connects.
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
  block ()
    sock := make(<tcp-server-socket>, address: addr);
    while (#t)
      let (peer-socket, peer-addr) = accept(sock);
      let peer = host-port-string(peer-addr);
      format-out("New connection from %s\n", peer);
      force-out();
      make(<thread>,
           function: curry(echo-lines-from, peer-socket, peer));
    end;
  cleanup
    sock & close(sock);
  end;
end function;

// Loop echoing lines read from the peer until the peer closes the socket.
define function echo-lines-from
    (peer-socket :: <tcp-client-socket>, peer)
  block ()
    iterate loop ()
      let (data, nbytes) = read-bytes(peer-socket);
      if (nbytes > 0)
        let line = as(<byte-string>, copy-seq(data, end: nbytes));
        format-out("%s echoing %=\n", peer, line);
        force-out();
        write-bytes(peer-socket, line);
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
