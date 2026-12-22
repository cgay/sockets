Module: udp-echo-server

// This example demonstrates a UDP echo server. UDP has no connections, so one thread and one
// socket serve all clients.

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
    sock := make(<udp-server-socket>, address: args[0], port: 0);
    format-out("Listening on %s.\n", host-port-string(sock, sock.socket-port));
    force-out();
    while (#t)
      let (nbytes, peer-addr, peer-port)
        = receive-bytes(sock);
      let buf = sock.socket-input-buffer;
      let data = copy-seq(buf.buffer-data,
                          start: buf.buffer-bpos, end: buf.buffer-epos);
      buf.buffer-bpos := buf.buffer-epos; // consume the datagram
      format-out("Received %d bytes from %s: %=\n",
                 nbytes,
                 host-port-string(peer-addr, peer-port),
                 data);
      force-out();
      send-bytes(sock, data, address: peer-addr, port: peer-port);
    end;
  cleanup
    sock & close(sock);
  end;
end function;

main()
