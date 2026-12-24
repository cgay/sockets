Module: low-level-echo-client

// The purpose of this echo client implementation is to show how to use the low-level
// sockets interfaces: socket, connect, send-bytes, and receive-bytes.

// NOTE: This implementation of the echo client can deadlock if too much data is sent
// because it attempts (in a single thread) to send ALL data and then once that data has
// been sent it tries to read ALL data.  If system buffers aren't sufficient, send-bytes
// may hang waiting for buffers to free up, but they will never free up because we don't
// call receive-bytes until send-bytes finishes.  On macOS 15 it works for up to 1023
// bytes.  See threaded-echo-client or polling-echo-client for implementations that don't
// have that problem.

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
  let address = args[0];
  let port = iff(args.size > 1,
                 string-to-integer(args[1]),
                 0);
  let addr = make(<socket-address>, string: address);
  let sock-fd = socket(addr.address-family, $sock-stream, $af-unspec);
  connect(sock-fd, addr, port);
  format-out("Connected to %s\n", host-port-string(addr, port));
  format-out("""Enter "." on a line by itself to exit.\n""");
  force-out();
  // A raw socket descriptor has no buffer of its own, so we supply one to receive-bytes.
  let buf = make(<socket-buffer>);
  iterate loop ()
    let input = read-line(*standard-input*, on-end-of-stream: #f);
    if (input & input ~= ".")
      send-bytes(sock-fd, input);
      receive-bytes(sock-fd, buffer: buf, count: input.size);
      format-out("Received echo: %s\n",
                 map-as(<byte-string>, curry(as, <character>),
                        copy-sequence(buf.buffer-data,
                                      start: buf.buffer-bpos, end: buf.buffer-epos)));
      buf.buffer-bpos := buf.buffer-epos; // consume the echo
      force-out();
      loop();
    end;
  end;
end function;

main()
