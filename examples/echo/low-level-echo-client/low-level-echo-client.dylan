Module: low-level-echo-client

// The purpose of this echo client implementation is to show how to use the low-level
// sockets interfaces: socket, connect, send, and recv.

// NOTE: This implementation of the echo client can deadlock if too much data is sent
// because it attempts (in a single thread) to send ALL data and then once that data has
// been sent it tries to read ALL data.  If system buffers aren't sufficient, write-bytes
// may hang waiting for buffers to free up, but they will never free up because we don't
// call read-bytes until write-bytes finishes.  On macOS 15 it works for up to 1023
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
  let addr = make(<socket-address>, string: address, port: port);
  let sock-fd = socket(addr.address-family, $sock-stream, $af-unspec);
  connect(sock-fd, addr, port: port);
  format-out("Connected to %s\n", host-port-string(addr, port));
  format-out("""Enter "." on a line by itself to exit.\n""");
  force-out();
  iterate loop ()
    let input = read-line(*standard-input*, on-end-of-stream: #f);
    if (input & input ~= ".")
      send(sock-fd, input);
      let buffer = make(<byte-string>, size: input.size);
      let nbytes = recv(sock-fd, buffer, buffer.size);
      let response = copy-sequence(buffer, end: nbytes);
      format-out("Received echo: %s\n", response);
      force-out();
      loop();
    end;
  end;
end function;

main()
