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

define test test-tcp-send-bytes-types ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    let string = "-abc-";
    for (class in list(<byte-string>, <byte-vector>, <buffer>))
      let bytes = make(class, size: string.size);
      copy-bytes(bytes, 0, string, 0, string.size);
      assert-instance?(<bytes>, bytes);
      send-bytes(client, bytes, start: 1, end: 4);
      send-bytes(client, "\n");
      assert-equal("abc", receive-line(peer), "send %=", class);
    end;
    assert-false(instance?(#[1, 2], <bytes>));
  end);
end test;

define test test-tcp-addresses-and-ports ()
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<tcp-client-socket>,
                             address: "127.0.0.1", port: server.socket-port))
    let (peer, peer-address, peer-port) = accept(server);
    with-socket (peer = peer)
      assert-equal("127.0.0.1", client.socket-address.address-string);
      assert-equal(server.socket-port, client.socket-port, "a client has the server's port");
      let (client-address, client-port) = host-and-port(client);
      assert-equal("127.0.0.1", client-address.address-string);
      assert-equal(client-port, peer-port, "accept returns the client's port");
      assert-true(address-equal?(client-address, peer-address));
      assert-equal(client-port, peer.socket-port);
      assert-true(address-equal?(client-address, peer.socket-address));
      let (_, port) = host-and-port(peer.socket-descriptor);
      assert-equal(server.socket-port, port, "local port of an accepted socket");
    end;
  end;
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

define test test-tcp-receive-bytes-peek ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    let buf = peer.socket-input-buffer;
    send-bytes(client, "abc");
    assert-equal(3, receive-bytes(peer, flags: $msg-peek, timeout: 5));
    assert-equal("abc", buffered-string(peer));
    assert-equal(3, receive-bytes(peer, flags: $msg-peek, count: 10, timeout: 5),
                 "doesn't wait for count: bytes");
    buf.buffer-epos := buf.buffer-bpos;
    assert-equal(3, receive-bytes(peer, timeout: 5), "the data is still there");
    assert-equal("abc", buffered-string(peer));
    assert-signals(<socket-timeout-error>,
                   receive-bytes(peer, flags: $msg-peek, timeout: 0));
  end);
end test;

define test test-tcp-out-of-band ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    send-bytes(client, "!", flags: $msg-oob);
    assert-equal(1, receive-bytes(peer, flags: $msg-oob, timeout: 5));
    assert-equal("!", buffered-string(peer));
    peer.socket-input-buffer.buffer-bpos := peer.socket-input-buffer.buffer-epos;
    send-bytes(client, "abc", flags: $msg-dontroute);
    assert-equal(3, receive-bytes(peer, count: 3, timeout: 5, flags: $msg-waitall));
    assert-equal("abc", buffered-string(peer), "urgent data is separate");

    // Wait for urgent data.
    assert-signals(<socket-timeout-error>, receive-bytes(peer, flags: $msg-oob, timeout: 0));
    assert-signals(<socket-timeout-error>, receive-bytes(peer, flags: $msg-oob, timeout: 0.1));
    let sender = make(<thread>,
                      function: method ()
                                  sleep(0.1);
                                  send-bytes(client, "?", flags: $msg-oob);
                                end);
    assert-equal(1, receive-bytes(peer, flags: $msg-oob, timeout: 5));
    join-thread(sender);
    assert-equal("abc?", buffered-string(peer));
    close-client();
    assert-equal(0, receive-bytes(peer, flags: $msg-oob, timeout: 5), "end of input");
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

// When the server closes a connection first, the OS remembers the connection for a while. That
// must not prevent a new server from using the same port.
define test test-restart-server ()
  let port = #f;
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<tcp-client-socket>,
                             address: "127.0.0.1", port: server.socket-port),
               peer = accept(server))
    port := server.socket-port;
    close(peer);
    assert-equal(0, receive-bytes(client, timeout: 10));
  end;
  assert-no-errors(close(make(<tcp-server-socket>, address: "127.0.0.1", port: port)));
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

define test test-connect-tries-all-addresses ()
  let host = make(<host>, name: "test", addresses: #["::1", "127.0.0.1"]);
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0))
    // Nothing is listening at the first address.
    with-socket (client = make(<tcp-client-socket>,
                               address: host, port: server.socket-port),
                 peer = accept(server, timeout: 5))
      let (local-address) = host-and-port(client);
      assert-equal("127.0.0.1", local-address.address-string);
      assert-true(client.socket-address == host);
      send-bytes(client, "hi\n");
      assert-equal("hi", receive-line(peer, timeout: 5));
    end;
  end;
end test;

define test test-connect-all-addresses-fail ()
  let server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0);
  let port = server.socket-port;
  close(server);
  let host = make(<host>, name: "test", addresses: #["::1", "127.0.0.1"]);
  let fd = socket($af-inet, $sock-stream, $af-unspec);
  c-close(fd);
  assert-signals(<connection-refused-error>,
                 make(<tcp-client-socket>, address: host, port: port));
  let fd2 = socket($af-inet, $sock-stream, $af-unspec);
  c-close(fd2);
  assert-equal(fd, fd2, "the descriptor of each attempt was closed");
end test;

// On FreeBSD, connecting to a server whose listen queue is full fails with ECONNRESET
// instead of waiting.
define function full-listen-queue-waits? () => (waits? :: <boolean>, reason :: <string>)
  values($os-name ~== #"freebsd", "FreeBSD resets connections when the listen queue is full")
end function;

// Call `fn` when the listen queue of `server` is full, so that connecting to it waits.
define function call-with-full-listen-queue
    (server :: <tcp-server-socket>, fn :: <function>) => ()
  let clients = make(<stretchy-vector>);
  block ()
    let full?
      = block ()
          for (i from 0 below 100)
            add!(clients, make(<tcp-client-socket>,
                               address: server.socket-address, port: server.socket-port,
                               timeout: 0.2));
          end;
          #f
        exception (<socket-timeout-error>)
          #t
        end;
    assert-true(full?, "listen queue is full");
    fn();
  cleanup
    do(close, clients);
  end;
end function;

// The timeout must leave time to try the second address when the first doesn't respond.
define test test-connect-timeout-is-shared (when: full-listen-queue-waits?)
  with-socket (server1 = make(<tcp-server-socket>, address: "::1", port: 0, backlog: 1),
               server2 = make(<tcp-server-socket>,
                              address: "127.0.0.1", port: server1.socket-port))
    call-with-full-listen-queue(server1, method ()
      with-socket (client = make(<tcp-client-socket>,
                                 address: make(<host>, name: "test",
                                               addresses: #["::1", "127.0.0.1"]),
                                 port: server2.socket-port,
                                 timeout: 1))
        let (local-address) = host-and-port(client);
        assert-equal("127.0.0.1", local-address.address-string);
      end;
    end);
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

// --------------------------------------------------------------------------------
// Timeouts, waiting, and shutdown

define test test-sockets-are-nonblocking ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    assert-true(descriptor-nonblocking?(client.socket-descriptor), "client");
    assert-true(descriptor-nonblocking?(peer.socket-descriptor), "accepted socket");
  end);
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0))
    assert-true(descriptor-nonblocking?(server.socket-descriptor), "server");
  end;
end test;

define test test-invalid-timeout ()
  assert-signals(<socket-error>,
                 make(<tcp-server-socket>, address: "127.0.0.1", port: 0, timeout: -1));
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0))
    assert-false(server.socket-timeout, "no timeout by default");
    server.socket-timeout := 2.5;
    assert-equal(2.5, server.socket-timeout);
    assert-signals(<socket-error>, server.socket-timeout := -0.5);
    assert-signals(<socket-error>, accept(server, timeout: -1));
  end;
end test;

define test test-receive-timeout ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    assert-signals(<socket-timeout-error>, receive-bytes(peer, timeout: 0.1),
                   "timeout: argument");
    assert-signals(<socket-timeout-error>, receive-bytes(peer, timeout: 0),
                   "timeout: 0 doesn't wait");
    peer.socket-timeout := 0.1;
    assert-signals(<socket-timeout-error>, receive-bytes(peer), "socket's timeout");
    assert-signals(<socket-timeout-error>, receive-byte(peer), "receive-byte");
    assert-signals(<socket-timeout-error>, receive-line(peer), "receive-line");

    // Part of a line arrives, and then nothing more.
    send-bytes(client, "partial");
    assert-signals(<socket-timeout-error>, receive-line(peer),
                   "receive-line with an incomplete line");
    send-bytes(client, " line\n");
    assert-equal("partial line", receive-line(peer),
                 "data received before a timeout is kept in the buffer");

    // With count:, the timeout covers the whole call; data received so far is kept.
    send-bytes(client, "abc");
    assert-signals(<socket-timeout-error>, receive-bytes(peer, count: 10));
    assert-equal("abc", buffered-string(peer));

    // Data that is already available is received even with a timeout of 0.
    send-bytes(client, "xyz");
    assert-true(wait-for-socket(peer.socket-descriptor, timeout: 5));
    assert-equal(3, receive-bytes(peer, timeout: 0));
    assert-equal("abcxyz", buffered-string(peer));
  end);
end test;

define test test-receive-timeout-blocking-descriptor ()
  // The low-level API honors a timeout even if the descriptor is in blocking mode.
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    let fd = peer.socket-descriptor;
    descriptor-nonblocking?(fd) := #f;
    assert-false(descriptor-nonblocking?(fd));
    let buf = make(<socket-buffer>);
    assert-signals(<socket-timeout-error>,
                   receive-bytes(fd, buffer: buf, timeout: 0.1));
    send-bytes(client, "hi");
    assert-equal(2, receive-bytes(fd, buffer: buf, timeout: 5));
  end);
end test;

define test test-accept-timeout ()
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0))
    assert-signals(<socket-timeout-error>, accept(server, timeout: 0.1));
    server.socket-timeout := 0;
    assert-signals(<socket-timeout-error>, accept(server), "socket's timeout");
    with-socket (client = make(<tcp-client-socket>,
                               address: "127.0.0.1", port: server.socket-port),
                 peer = accept(server, timeout: 5))
      assert-false(peer.socket-timeout, "accepted socket doesn't inherit the timeout");
    end;
  end;
end test;

define test test-connect-timeout (when: full-listen-queue-waits?)
  // Fill the server's listen queue without accepting. On Linux, once the queue is full
  // new connection attempts are ignored rather than refused, so connect waits.
  with-socket (server = make(<tcp-server-socket>,
                             address: "127.0.0.1", port: 0, backlog: 1))
    let clients = make(<stretchy-vector>);
    block ()
      let timed-out?
        = block (return)
            for (i from 0 below 100)
              add!(clients, make(<tcp-client-socket>,
                                 address: "127.0.0.1", port: server.socket-port,
                                 timeout: 0.2));
            end;
            #f
          exception (<socket-timeout-error>)
            #t
          end;
      assert-true(timed-out?, "connect timed out with a full listen queue");
      assert-true(clients.size > 0, "some connections succeeded before the timeout");
    cleanup
      do(close, clients);
    end;
  end;
end test;

define test test-send-timeout ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    // The peer never reads, so once the socket buffers fill send can't make progress.
    socket-option(client, $so-sndbuf) := 4096;
    socket-option(peer, $so-rcvbuf) := 4096;
    let data = make(<byte-string>, size: 10_000_000, fill: 'x');
    assert-signals(<socket-timeout-error>, send-bytes(client, data, timeout: 0.2));
    client.socket-timeout := 0.1;
    assert-signals(<socket-timeout-error>, send-bytes(client, data), "socket's timeout");
  end);
end test;

define test test-send-timeout-bytes-sent ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    socket-option(client, $so-sndbuf) := 4096;
    socket-option(peer, $so-rcvbuf) := 4096;
    // More than fits in the socket buffers.
    let start = 5;
    let data = make(<byte-string>, size: 10_000_000, fill: 'x');
    let err = block ()
                send-bytes(client, data, start: start, timeout: 0.2);
                #f
              exception (err :: <socket-timeout-error>)
                err
              end;
    let sent = err & err.socket-error-bytes-sent;
    assert-instance?(<integer>, sent);
    assert-true(0 < sent & sent < data.size - start, "%= bytes were sent", sent);
    // The peer receives exactly the data that the error says was sent.
    close-client();
    let buf = peer.socket-input-buffer;
    let received = 0;
    iterate loop ()
      buf.buffer-bpos := 0;
      buf.buffer-epos := 0;
      let n = receive-bytes(peer, timeout: 10);
      if (n > 0)
        received := received + n;
        loop();
      end;
    end;
    assert-equal(sent, received);
  end);
  assert-false(make(<socket-error>, format-string: "x").socket-error-bytes-sent,
               "#f if not signalled by send-bytes");
end test;

define test test-wait-for-socket ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    let (input?, output?) = wait-for-socket(peer, timeout: 0);
    assert-false(input?, "nothing to read");
    assert-false(output?, "output not requested");
    let (input?, output?) = wait-for-socket(peer, input?: #t, output?: #t, timeout: 0);
    assert-false(input?, "still nothing to read");
    assert-true(output?, "can write");
    assert-false(wait-for-socket(peer, timeout: 0.1), "waits for the timeout");
    assert-signals(<socket-error>, wait-for-socket(peer, input?: #f));

    send-bytes(client, "ab");
    assert-true(wait-for-socket(peer, timeout: 5), "data arrived");
    assert-equal(as(<integer>, 'a'), receive-byte(peer));
    // "b" is now in peer's input buffer, so peer is ready even though there is
    // nothing more to receive from the OS.
    assert-false(wait-for-socket(peer.socket-descriptor, timeout: 0),
                 "descriptor has no more data");
    assert-true(wait-for-socket(peer, timeout: 0), "buffered data counts as ready");
    assert-equal(as(<integer>, 'b'), receive-byte(peer));

    close-client();
    assert-true(wait-for-socket(peer, timeout: 5), "end of input counts as ready");
    assert-equal(0, receive-bytes(peer, timeout: 0));
  end);
end test;

define test test-shutdown ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    send-bytes(client, "request");
    shutdown(client, #"output");
    assert-equal("request", receive-line(peer), "data sent before shutdown arrives");
    assert-equal(0, receive-bytes(peer, timeout: 5), "then end of input");
    // The other direction still works.
    send-bytes(peer, "response");
    shutdown(peer, #"both");
    assert-equal("response", receive-line(client, timeout: 5));
    assert-signals(<socket-error>, send-bytes(client, "more"),
                   "can't send after shutting down output");
  end);
end test;

// On macOS shutting down both directions fails if input is already shut down.
define test test-shutdown-both-after-end-of-input ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    shutdown(client, #"output");
    assert-equal(0, receive-bytes(peer, timeout: 5));
    assert-no-errors(shutdown(peer, #"both"));
    assert-equal(0, receive-bytes(client, timeout: 5), "output was shut down");
  end);
  let fd = socket($af-inet, $sock-stream, $af-unspec);
  block ()
    assert-signals(<socket-error>, shutdown(fd, #"both"), "not connected");
  cleanup
    c-close(fd);
  end;
end test;
