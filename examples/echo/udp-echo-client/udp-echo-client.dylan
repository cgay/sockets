Module: udp-echo-client

define function main ()
  let args = application-arguments();
  if (~member?(args.size, #[1, 2]))
    format-out("Usage: %s address port\n", application-name());
    exit-application(2);
  end;
  let port = string-to-integer(args[1]);
  let addr = args[0];
  let sock = #f;
  block()
    sock := make(<udp-client-socket>, address: addr, port: port);
    format-out("Connected to %s\n", host-port-string(sock, port));
    format-out("""Enter "." to quit.\n""");
    force-out();
    iterate loop ()
      let line = read-line(*standard-input*, on-end-of-stream: ".");
      unless (line = ".")
        format-out("Sending %d bytes.\n", line.size); force-out();
        send-bytes(sock, line);
        let nbytes = receive-bytes(sock, count: line.size);
        let buf = sock.socket-input-buffer;
        format-out("Received %d bytes: %=\n", nbytes,
                   map-as(<byte-string>, curry(as, <character>),
                          copy-seq(buf.buffer-data,
                                   start: buf.buffer-bpos, end: buf.buffer-epos)));
        buf.buffer-bpos := buf.buffer-epos; // consume the reply
        force-out();
        loop();
      end;
    end iterate;
  cleanup
    if (sock)
      format-out("Bye.\n");
      force-out();
      close(sock);
      sock := #f;
    end;
  exception (err :: <socket-error>)
    format-err("Error: %s\n", err);
    force-err();
  end block;
end function;

main()
