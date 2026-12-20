Module: sockets-test-suite

// Return the unconsumed data in sock's input buffer as a string.
define function buffered-string (sock :: <socket>) => (s :: <string>)
  let buf = sock.socket-input-buffer;
  let s = make(<byte-string>, size: buf.buffer-epos - buf.buffer-bpos);
  for (i from buf.buffer-bpos below buf.buffer-epos,
       j from 0)
    s[j] := as(<character>, buf.buffer-data[i]);
  end;
  s
end function;

// Make a connected TCP client and server-side peer socket over loopback and call
// `fn(client, peer, close-client)`, where `close-client()` closes the client socket so
// that the peer sees end of input. All sockets are closed afterward.
define function call-with-tcp-pair (address :: <string>, fn :: <function>)
  let server = #f;
  let client = #f;
  let peer = #f;
  block ()
    server := make(<tcp-server-socket>, address: address, port: 0);
    client := make(<tcp-client-socket>, address: address, port: server.socket-port);
    // The connection is already queued, so accept doesn't block.
    peer := accept(server);
    local method close-client ()
            close(client);
            client := #f;
          end;
    fn(client, peer, close-client);
  cleanup
    peer & close(peer);
    client & close(client);
    server & close(server);
  end;
end function;

define function check-receive-lines (address :: <string>)
  call-with-tcp-pair(address, method (client, peer, close-client)
    send-bytes(client, "line one\r\nline two\nthree");
    close-client();
    let (line1, nl1?) = receive-line(peer);
    assert-equal("line one", line1, "CRLF line");
    assert-true(nl1?);
    let (line2, nl2?) = receive-line(peer);
    assert-equal("line two", line2, "LF line");
    assert-true(nl2?);
    let (line3, nl3?) = receive-line(peer);
    assert-equal("three", line3, "last line without newline");
    assert-false(nl3?);
    let (line4, nl4?) = receive-line(peer);
    assert-equal("", line4, "empty line after end of input");
    assert-false(nl4?);
  end);
end function;

define test test-tcp-receive-line-ipv4 ()
  check-receive-lines("127.0.0.1");
end test;

define test test-tcp-receive-line-ipv6 ()
  check-receive-lines("::1");
end test;

define test test-tcp-receive-bytes-count ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    // Larger than the default buffer so the buffer must grow.
    let nbytes = 10000;
    let data = make(<byte-string>, size: nbytes, fill: 'x');
    data[nbytes - 1] := 'z';
    send-bytes(client, data);
    let n = receive-bytes(peer, count: nbytes);
    assert-equal(nbytes, n);
    let buf = peer.socket-input-buffer;
    assert-equal(nbytes, buf.buffer-epos - buf.buffer-bpos,
                 "receive-bytes advances buffer-epos");
    assert-equal(data, buffered-string(peer));
  end);
end test;

define test test-tcp-receive-bytes-descriptor ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    let fd = peer.socket-descriptor;
    assert-signals(<socket-error>, receive-bytes(fd),
                   "a descriptor requires a buffer: argument");
    assert-signals(<socket-error>, receive-bytes(peer, buffer: make(<socket-buffer>)),
                   "a <socket> rejects a buffer: argument");
    let nbytes = 10000;
    let data = make(<byte-string>, size: nbytes, fill: 'x');
    send-bytes(client, data);
    let buf = make(<socket-buffer>);
    assert-equal(nbytes, receive-bytes(fd, buffer: buf, count: nbytes));
    assert-equal(nbytes, buf.buffer-epos - buf.buffer-bpos);
    assert-equal(0, peer.socket-input-buffer.buffer-epos,
                 "the socket's own buffer is not used");
    close-client();
    assert-equal(0, receive-bytes(fd, buffer: buf), "0 at end of input");
  end);
end test;

define test test-tcp-receive-byte ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    send-bytes(client, "ab");
    assert-equal(as(<integer>, 'a'), receive-byte(peer));
    assert-equal(as(<integer>, 'b'), receive-byte(peer));
    close-client();
    assert-false(receive-byte(peer), "#f at end of input");
  end);
end test;

define test test-crlf-only ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    send-bytes(client, "a\nb\r\nc\r\n");
    let (line1, nl1?) = receive-line(peer, eol-rule: $crlf-only);
    assert-equal("a\nb", line1, "bare LF is part of the line");
    assert-true(nl1?);
    let (line2, nl2?) = receive-line(peer, eol-rule: $crlf-only);
    assert-equal("c", line2);
    assert-true(nl2?);
  end);
end test;

define test test-address-in-use-error ()
  let server1 = #f;
  let server2 = #f;
  block ()
    server1 := make(<tcp-server-socket>, address: "127.0.0.1", port: 0);
    let err = block ()
                server2 := make(<tcp-server-socket>,
                                address: "127.0.0.1", port: server1.socket-port);
                #f
              exception (err :: <socket-error>)
                err
              end;
    assert-instance?(<address-in-use-error>, err);
    assert-instance?(<integer>, err & err.socket-error-errno);
  cleanup
    server2 & close(server2);
    server1 & close(server1);
  end;
end test;

define test test-connection-refused-error ()
  // Get a port that nothing is listening on by binding a server and closing it.
  let server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0);
  let port = server.socket-port;
  close(server);
  let client = #f;
  block ()
    let err = block ()
                client := make(<tcp-client-socket>, address: "127.0.0.1", port: port);
                #f
              exception (err :: <socket-error>)
                err
              end;
    assert-instance?(<connection-refused-error>, err);
    assert-instance?(<integer>, err & err.socket-error-errno);
  cleanup
    client & close(client);
  end;
end test;

// --------------------------------------------------------------------------------
// Closing sockets

// The OS gives out the lowest unused descriptor number, so a descriptor that was just
// closed is reused by the next socket. These tests depend on that.

define test test-close-twice ()
  let sock1 = make(<tcp-server-socket>, address: "127.0.0.1", port: 0);
  let fd = socket-descriptor(sock1, error?: #f);
  close(sock1);
  assert-false(socket-descriptor(sock1, error?: #f), "descriptor is #f after close");
  let sock2 = #f;
  block ()
    sock2 := make(<tcp-server-socket>, address: "127.0.0.1", port: 0);
    assert-equal(fd, socket-descriptor(sock2, error?: #f), "descriptor number was reused");
    assert-no-errors(close(sock1), "closing a closed socket does nothing");
    // If the second close had closed sock2's descriptor, getsockopt would fail with
    // EBADF.
    assert-no-errors(socket-option(sock2, $so-type),
                     "the socket that reused the descriptor is still open");
  cleanup
    sock2 & close(sock2);
  end;
end test;

define test test-use-after-close ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    let sock = client;
    close-client();
    assert-signals(<socket-error>, send-bytes(sock, "x"));
    assert-signals(<socket-error>, receive-bytes(sock));
    assert-signals(<socket-error>, socket-option(sock, $so-type));
    assert-signals(<socket-error>, socket-descriptor(sock));
    assert-false(socket-descriptor(sock, error?: #f));
  end);
end test;

define test test-failed-connect-closes-descriptor ()
  // Get a port that nothing is listening on by binding a server and closing it.
  let server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0);
  let port = server.socket-port;
  close(server);
  let fd = socket($af-inet, $sock-stream, $af-unspec);
  c-close(fd);
  assert-signals(<connection-refused-error>,
                 make(<tcp-client-socket>, address: "127.0.0.1", port: port));
  // If the failed make leaked its descriptor, the next socket gets a different number.
  let fd2 = socket($af-inet, $sock-stream, $af-unspec);
  c-close(fd2);
  assert-equal(fd, fd2, "descriptor of the failed connection was closed");
end test;

define test test-with-socket ()
  let saved = #f;
  let port = with-socket (sock = make(<tcp-server-socket>,
                                      address: "127.0.0.1", port: 0))
               saved := sock;
               assert-true(socket-descriptor(sock));
               sock.socket-port
             end;
  assert-equal(saved.socket-port, port, "with-socket returns the body's value");
  assert-false(socket-descriptor(saved, error?: #f), "socket closed on normal exit");

  block ()
    with-socket (sock = make(<tcp-server-socket>, address: "127.0.0.1", port: 0))
      saved := sock;
      error("oops");
    end;
  exception (<simple-error>)
    #f
  end;
  assert-false(socket-descriptor(saved, error?: #f), "socket closed on error exit");
end test;

define test test-with-socket-multiple ()
  let (saved-server, saved-client, saved-peer) = values(#f, #f, #f);
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0),
               client :: <tcp-client-socket>
                 = make(<tcp-client-socket>,
                        address: "127.0.0.1", port: server.socket-port),
               peer = accept(server))
    saved-server := server;
    saved-client := client;
    saved-peer := peer;
    send-bytes(client, "hi\n");
    assert-equal("hi", receive-line(peer));
    close(client);              // closing early is fine
  end;
  assert-false(socket-descriptor(saved-server, error?: #f));
  assert-false(socket-descriptor(saved-client, error?: #f));
  assert-false(socket-descriptor(saved-peer, error?: #f));
end test;
