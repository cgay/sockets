Module: udp-echo-server

// This example demonstrates a UDP echo server that spawns a thread per connection.

define function main ()
  let args = application-arguments();
  if (args.size ~== 1)
    format-out("""
               Usage: %s address

               Address may be any local IP address like "127.0.0.1", "::1", or just "::".
               An available port is chosen automatically.

               """, application-name());
    exit-application(2);
  end;
  let sock = #f;
  block ()
    sock := make(<udp-server-socket>, address: args[0]);
    format-out("Listening on %s.\n", host-port-string(sock, sock.socket-port));
    force-out();
    let buffer = make(<byte-string>, size: 1000);
    while (#t)
      let (nbytes, peer-addr, peer-port)
        = read-bytes(sock, buffer);
      format-out("Received %d bytes from %s: %=\n",
                 nbytes,
                 host-port-string(peer-addr, peer-port),
                 copy-seq(buffer, end: nbytes));
      force-out();
      write-bytes(sock, buffer, end: nbytes, address: peer-addr, port: peer-port);
    end;
  cleanup
    sock & close(sock);
  end;
end function;

main()
