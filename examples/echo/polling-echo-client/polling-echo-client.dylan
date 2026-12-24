Module: polling-echo-client

// This implementation of the echo client avoids the buffering deadlock described in
// low-level-echo-client.dylan without using a second thread. It uses wait-for-socket to find
// out whether it can send, receive, or both, and never waits for only one of them.

define function main ()
  let args = application-arguments();
  if (~member?(args.size, #[1, 2]))
    format-out("""
               Usage: %s address [port]

               Address may be a host name, an IP address, or a unix socket pathname.
               Port is required unless address is a unix socket pathname.

               """, application-name());
    exit-application(2);
  end;
  let addr = make(<socket-address>, string: args[0]);
  let port = iff(args.size > 1,
                 string-to-integer(args[1]),
                 0);
  block ()
    with-socket (sock = if (instance?(addr, <unix-address>))
                          make(<unix-client-socket>, address: addr)
                        else
                          make(<tcp-client-socket>, address: addr, port: port)
                        end)
      format-out("Connected to %s\n", host-port-string(sock, port));
      format-out("""Enter "." to quit.\n""");
      force-out();
      iterate loop ()
        let line = read-line(*standard-input*, on-end-of-stream: ".");
        if (line ~= ".")
          format-out("Sending %d bytes.\n", line.size);
          force-out();
          let reply = echo(sock, line);
          format-out("Received %d bytes: %s\n", reply.size, reply);
          force-out();
          if (reply.size == line.size)
            loop();
          else
            format-out("The server closed the connection.\n");
          end;
        end;
      end iterate;
    end;
  exception (err :: <socket-error>)
    format-err("Error: %s\n", err);
    force-err();
  end;
end function;

// Send `data` and return the server's reply, which is the same size unless the server closes
// the connection.
define function echo
    (sock :: <client-socket>, data :: <byte-string>) => (reply :: <byte-string>)
  let reply = make(<byte-string>, size: data.size);
  iterate loop (sent :: <integer> = 0, received :: <integer> = 0)
    if (received == data.size)
      reply
    else
      let (input-ready?, output-ready?)
        = wait-for-socket(sock, input?: #t, output?: sent < data.size);
      let nsent = iff(output-ready?, send-some(sock, data, sent), 0);
      let nreceived = iff(input-ready?, receive-some(sock, reply, received), 0);
      if (input-ready? & nreceived == 0)
        copy-sequence(reply, end: received) // end of input
      else
        loop(sent + nsent, received + nreceived)
      end
    end
  end iterate
end function;

// Send as much of `data`, beginning at `start`, as the OS will accept without waiting.
// Returns the number of bytes sent.
define function send-some
    (sock :: <client-socket>, data :: <byte-string>, start :: <integer>)
 => (nbytes :: <integer>)
  block ()
    send-bytes(sock, data, start: start, timeout: 0);
    data.size - start
  exception (err :: <socket-timeout-error>)
    err.socket-error-bytes-sent
  end
end function;

// Receive the data that is available and store it in `reply`, beginning at `start`. Returns
// the number of bytes received, or 0 at end of input.
define function receive-some
    (sock :: <client-socket>, reply :: <byte-string>, start :: <integer>)
 => (nbytes :: <integer>)
  let nbytes = receive-bytes(sock);
  let buf = sock.socket-input-buffer;
  for (i from buf.buffer-bpos below buf.buffer-epos,
       j from start)
    reply[j] := as(<character>, buf.buffer-data[i]);
  end;
  buf.buffer-bpos := buf.buffer-epos; // consume the data
  nbytes
end function;

main()
