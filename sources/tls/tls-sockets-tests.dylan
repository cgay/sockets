Module: tls-sockets-test-suite


// Write a file in the test's directory and return its name.
define function make-file (name :: <string>, contents :: <string>) => (file :: <string>)
  let file = merge-locators(as(<file-locator>, name), test-temp-directory());
  with-open-file (stream = file, direction: #"output", if-exists: #"replace")
    write(stream, contents);
  end;
  as(<string>, file)
end function;

define function make-server-context
    (#rest options, #key certificate = $server-certificate, key = $server-key,
     #all-keys)
 => (context :: <tls-server-context>)
  apply(make, <tls-server-context>,
        certificate-file: make-file("server.crt", certificate),
        key-file: make-file("server.key", key),
        remove-keys(options, #"certificate", #"key"))
end function;

define function remove-keys (options :: <sequence>, #rest keys) => (options :: <sequence>)
  let result = make(<stretchy-vector>);
  for (i from 0 below options.size by 2)
    if (~member?(options[i], keys))
      add!(result, options[i]);
      add!(result, options[i + 1]);
    end;
  end;
  result
end function;

define function make-client-context (#rest options) => (context :: <tls-client-context>)
  apply(make, <tls-client-context>,
        certificate-authorities: make-file("ca.crt", $ca-certificate), options)
end function;

// Connect two TCP sockets and call `fn` with both. The timeout is in case of a bug.
define function call-with-tcp-pair (fn :: <function>) => (#rest results)
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<tcp-client-socket>, address: "127.0.0.1",
                             port: server.socket-port, timeout: 10),
               peer = accept(server))
    peer.socket-timeout := 10;
    fn(client, peer)
  end
end function;

// Return the value of `fn`, or the error that it signals.
define function value-or-error (fn :: <function>) => (value :: <object>)
  block ()
    fn()
  exception (err :: <error>)
    err
  end
end function;

// Do the handshake at both ends, and return the two sockets, or an error in place of either.
define function start-both
    (client :: <client-socket>, peer :: <client-socket>, client-context :: <tls-client-context>,
     server-context :: <tls-server-context>, #rest options)
 => (client :: <object>, peer :: <object>)
  let tls-peer = #f;
  let thread = make(<thread>,
                    function: method ()
                                tls-peer
                                  := value-or-error(curry(start-tls, peer, server-context));
                              end);
  let tls-client
    = value-or-error(method () apply(start-tls, client, client-context, options) end);
  join-thread(thread);
  values(tls-client, tls-peer)
end function;

// Call `fn` with both ends of a TLS connection.
define function call-with-tls-pair
    (fn :: <function>,
     #key client-context = make-client-context(), server-context = make-server-context(),
          host-name = "server.test")
 => (#rest results)
  call-with-tcp-pair
    (method (client, peer)
       let (client, peer) = start-both(client, peer, client-context, server-context,
                                       host-name: host-name);
       block ()
         for (sock in list(client, peer))
           if (instance?(sock, <error>))
             error(sock);
           end;
         end;
         fn(client, peer)
       cleanup
         for (sock in list(client, peer))
           if (instance?(sock, <socket>))
             close(sock, abort?: #t);
           end;
         end;
       end
     end)
end function;

// Return what the client gets from start-tls.
define function client-result
    (#key client-context = make-client-context(), server-context = make-server-context(),
          host-name = "server.test")
 => (result :: <object>)
  call-with-tcp-pair
    (method (client, peer)
       let (client, peer) = start-both(client, peer, client-context, server-context,
                                       host-name: host-name);
       for (sock in list(client, peer))
         if (instance?(sock, <socket>))
           close(sock);
         end;
       end;
       client
     end)
end function;

define test test-round-trip ()
  call-with-tls-pair
    (method (client, peer)
       send-bytes(client, "hello\r\nthere");
       assert-equal("hello", receive-line(peer));
       send-bytes(peer, "xgoodbye\nx", start: 1, end: 9);
       assert-equal("goodbye", receive-line(client));
       assert-equal("TLSv1.3", client.tls-version);
       assert-equal("server.test", peer.tls-server-name);
       assert-false(client.tls-protocol);
       // The rest of the line, and then the end of input, which can be read again.
       close(client);
       assert-equal("there", receive-line(peer));
       assert-equal(0, receive-bytes(peer));
       assert-equal(0, receive-bytes(peer));
     end);
end test;

define test test-tls-1-2 ()
  // Nothing in this library limits the version to 1.2, but it's the oldest that's allowed.
  assert-instance?(<tls-socket>,
                   client-result(client-context: make-client-context(minimum-version: #"tls-1.3"),
                                 server-context: make-server-context(minimum-version: #"tls-1.2")));
end test;

define constant $large-size :: <integer> = 3000000;

define function large-data () => (data :: <byte-vector>)
  let data = make(<byte-vector>, size: $large-size, fill: 0);
  for (i from 0 below data.size)
    data[i] := modulo(i * 7 + floor/(i, 251), 256);
  end;
  data
end function;

define function receive-all (sock :: <socket>, nbytes :: <integer>) => (data :: <byte-vector>)
  let data = make(<byte-vector>, size: nbytes, fill: 0);
  let buffer = sock.socket-input-buffer;
  iterate loop (count = 0)
    if (count < nbytes)
      buffer.buffer-bpos := 0;
      buffer.buffer-epos := 0;
      let n = receive-bytes(sock);
      if (n == 0)
        copy-sequence(data, end: count)
      else
        for (i from 0 below n)
          data[count + i] := buffer.buffer-data[i];
        end;
        loop(count + n)
      end
    else
      data
    end
  end
end function;

// Both ends send at the same time as they receive, in different threads.
define test test-large-data-both-ways ()
  let data = large-data();
  call-with-tls-pair
    (method (client, peer)
       let senders = map(method (sock)
                           make(<thread>, function: curry(send-bytes, sock, data))
                         end,
                         list(client, peer));
       let received = #f;
       let receiver = make(<thread>,
                           function: method () received := receive-all(peer, $large-size) end);
       assert-true(receive-all(client, $large-size) = data, "client received everything");
       do(join-thread, senders);
       join-thread(receiver);
       assert-true(received = data, "server received everything");
     end);
end test;

define test test-receive-count ()
  call-with-tls-pair
    (method (client, peer)
       // Each is sent in a record of its own.
       for (s in #("ab", "cd", "ef"))
         send-bytes(client, s);
       end;
       assert-equal(5, receive-bytes(peer, count: 5));
       assert-equal(5, peer.socket-input-buffer.buffer-epos);
       close(client);
       assert-equal(1, receive-bytes(peer, count: 5), "fewer at end of input");
       assert-signals(<socket-error>, receive-bytes(peer, buffer: make(<socket-buffer>)),
                      "buffer: is an error");
     end);
end test;

define test test-verification ()
  assert-instance?(<tls-socket>, client-result());
  assert-instance?(<tls-socket>, client-result(host-name: "SERVER.test."));
  assert-instance?(<tls-socket>, client-result(host-name: "127.0.0.1"));
  assert-instance?(<tls-certificate-error>, client-result(host-name: "127.0.0.2"),
                   "wrong address");
  assert-instance?(<tls-certificate-error>, client-result(host-name: "example.com"),
                   "wrong name");
  assert-instance?(<tls-certificate-error>,
                   client-result(server-context:
                                   make-server-context(certificate: $expired-certificate,
                                                       key: $expired-key)),
                   "expired certificate");
  assert-instance?(<tls-certificate-error>,
                   client-result(client-context: make(<tls-client-context>)),
                   "unknown certificate authority");
  let careless = make(<tls-client-context>, verify?: #f);
  assert-instance?(<tls-socket>, client-result(client-context: careless, host-name: #f));
  assert-instance?(<tls-socket>, client-result(client-context: careless, host-name: "a.b"));
end test;

// If certificates aren't checked, other errors aren't blamed on them.
define test test-error-without-verification ()
  call-with-tls-pair
    (method (client, peer)
       send-bytes(peer, "x");
       assert-equal(1, receive-bytes(client));
       // This makes the peer's OpenSSL send an alert, since version 3.
       shutdown(peer.socket-descriptor, #"input");
       assert-signals(<tls-truncation-error>, receive-bytes(peer),
                      "end of input without warning is an error");
       close(peer, abort?: #t);
       let err = value-or-error(curry(receive-bytes, client));
       assert-instance?(<tls-error>, err);
       assert-false(instance?(err, <tls-certificate-error>), "%s", err);
     end,
     client-context: make(<tls-client-context>, verify?: #f));
end test;

define test test-start-tls-arguments ()
  local method start (context, #rest options)
          call-with-tcp-pair(method (client, peer)
                               let result = value-or-error(method ()
                                                             apply(start-tls, client, context,
                                                                   options)
                                                           end);
                               assert-false(socket-descriptor(client, error?: #f),
                                            "the socket is closed after an error");
                               result
                             end)
        end;
  assert-instance?(<tls-error>, start(make-client-context()), "host name is required");
  assert-instance?(<tls-error>, start(make-client-context(), host-name: ""), "empty host name");
  assert-instance?(<tls-error>, start(make-client-context(), host-name: "a\0b"),
                   "NUL in a host name");
  assert-instance?(<tls-error>, start(make-server-context(), host-name: "a"),
                   "host name in a server");
  let context = make-server-context();
  close(context);
  close(context);
  assert-instance?(<tls-error>, start(context), "closed context");
  // Data that arrived without encryption must not be taken for data that was encrypted.
  call-with-tcp-pair(method (client, peer)
                       send-bytes(peer, "x");
                       receive-bytes(client);
                       assert-signals(<tls-error>,
                                      start-tls(client, make-client-context(), host-name: "a"),
                                      "data before TLS is an error");
                     end);
end test;

define test test-invalid-contexts ()
  assert-signals(<tls-error>, make(<tls-server-context>), "no certificate is an error");
  assert-signals(<tls-error>,
                 make(<tls-server-context>, certificate-file: "/no/such/file", key-file: "/x"),
                 "missing certificate file is an error");
  assert-signals(<tls-error>, make-server-context(key: $other-key),
                 "key for another certificate is an error");
  assert-signals(<tls-error>, make-server-context(key: $locked-key),
                 "key with a password is an error");
  assert-signals(<tls-error>,
                 make(<tls-client-context>, certificate-authorities: "/no/such/file"),
                 "missing file of certificate authorities is an error");
  assert-signals(<tls-error>, make-client-context(verify?: #f),
                 "certificate authorities without verification is an error");
  for (protocol in list("", make(<string>, size: 256, fill: 'a'), 1))
    assert-signals(<tls-error>, make-client-context(protocols: list(protocol)),
                   "invalid protocol is an error");
  end;
end test;

define test test-protocols ()
  local method selected (client-protocols, server-protocols)
          call-with-tls-pair(method (client, peer)
                               assert-equal(client.tls-protocol, peer.tls-protocol);
                               client.tls-protocol
                             end,
                             client-context: make-client-context(protocols: client-protocols),
                             server-context: make-server-context(protocols: server-protocols))
        end;
  // The server's order counts.
  assert-equal("h2", selected(#("http/1.1", "h2"), #("h2", "http/1.1")));
  assert-equal("http/1.1", selected(#("http/1.1"), #("h2", "http/1.1")));
  assert-false(selected(#(), #("h2")));
  assert-false(selected(#("h2"), #()));
  assert-signals(<tls-error>, selected(#("h3"), #("h2")), "no protocol in common is an error");
end test;

define test test-server-names ()
  let context = make-server-context();
  let other = make(<tls-server-context>,
                   certificate-file: make-file("other.crt", $other-certificate),
                   key-file: make-file("other.key", $other-key),
                   protocols: #("other"));
  add-server-name(context, "other.test", other);
  add-server-name(context, "*.wild.test", other);
  // The first context keeps what it needs.
  close(other);
  // The certificate wouldn't be valid if it were the wrong one.
  for (name in #("server.test", "other.test", "OTHER.test", "a.wild.test"),
       protocol in #(#f, "other", "other", "other"))
    assert-equal(protocol,
                 call-with-tls-pair(method (client, peer) client.tls-protocol end,
                                    client-context: make-client-context(protocols: #("other")),
                                    server-context: context, host-name: name));
  end;
  for (name in #("a.b.wild.test", "wild.test"))
    assert-instance?(<tls-certificate-error>,
                     client-result(server-context: context, host-name: name),
                     "no certificate for %s", name);
  end;
end test;

define test test-truncation ()
  call-with-tls-pair
    (method (client, peer)
       send-bytes(client, "x");
       // Receive the session tickets, because closing a TCP socket that has unread data resets the
       // connection.
       wait-for-socket(client, timeout: 0.1);
       close(client, abort?: #t);
       assert-equal(1, receive-bytes(peer));
       assert-signals(<tls-truncation-error>, receive-bytes(peer),
                      "closing without warning is an error");
     end);
end test;

define test test-shutdown ()
  call-with-tls-pair
    (method (client, peer)
       send-bytes(client, "x");
       shutdown(client, #"output");
       assert-equal("x", receive-line(peer));
       assert-equal(0, receive-bytes(peer));
       assert-signals(<socket-error>, send-bytes(client, "y"),
                      "sending after the end is an error");
       // The other direction still works.
       send-bytes(peer, "z\n");
       assert-equal("z", receive-line(client));
     end);
end test;

define test test-close ()
  call-with-tls-pair
    (method (client, peer)
       close(client);
       close(client);
       assert-signals(<socket-error>, send-bytes(client, "x"), "sending when closed is an error");
       assert-signals(<socket-error>, receive-bytes(client), "receiving when closed is an error");
       assert-signals(<socket-error>, wait-for-socket(client), "waiting when closed is an error");
       assert-signals(<socket-error>, client.tls-version, "no version when closed");
     end);
end test;

define test test-close-context ()
  let context = make-server-context(protocols: #("a"));
  call-with-tls-pair(method (client, peer)
                       close(context);
                       send-bytes(peer, "x\n");
                       assert-equal("x", receive-line(client));
                       assert-equal("a", peer.tls-protocol);
                     end,
                     client-context: make-client-context(protocols: #("a")),
                     server-context: context);
end test;

define test test-wait-for-socket ()
  call-with-tls-pair
    (method (client, peer)
       // The server has sent session tickets, but those aren't data.
       assert-true(wait-for-socket(client.socket-descriptor, timeout: 1),
                   "there is something to receive");
       let (input?, output?) = wait-for-socket(client, output?: #t, timeout: 0.1);
       assert-false(input?);
       assert-true(output?);
       assert-false(wait-for-socket(client, timeout: 0.1));
       send-bytes(peer, "abc");
       assert-true(wait-for-socket(client, timeout: 5));
       // All of the record has been received from the socket, but not all by this.
       receive-bytes(client, count: 1);
       client.socket-input-buffer.buffer-bpos := client.socket-input-buffer.buffer-epos;
       assert-true(wait-for-socket(client, timeout: 0));
       receive-bytes(client);
       client.socket-input-buffer.buffer-bpos := client.socket-input-buffer.buffer-epos;
       assert-false(wait-for-socket(client, timeout: 0));
       close(peer);
       assert-true(wait-for-socket(client, timeout: 5), "ready at end of input");
       assert-equal(0, receive-bytes(client));
     end);
end test;

define test test-timeouts ()
  // The other end never says anything.
  call-with-tcp-pair
    (method (client, peer)
       assert-signals(<socket-timeout-error>,
                      start-tls(client, make-client-context(), host-name: "a", timeout: 0.1),
                      "handshake that takes too long is an error");
     end);
  call-with-tls-pair
    (method (client, peer)
       assert-signals(<socket-timeout-error>, receive-bytes(client, timeout: 0.1),
                      "receive that takes too long is an error");
       client.socket-timeout := 0;
       assert-signals(<socket-timeout-error>, receive-bytes(client),
                      "receive that would wait is an error");
       // Neither of those affects the connection.
       client.socket-timeout := 5;
       send-bytes(peer, "x\n");
       assert-equal("x", receive-line(client));
       // More than the system's buffers hold.
       let err = value-or-error(method ()
                                  let bytes = make(<byte-string>, size: 20000000, fill: 'a');
                                  send-bytes(client, bytes, timeout: 0.2)
                                end);
       assert-instance?(<socket-timeout-error>, err);
       assert-true(err.socket-error-bytes-sent > 0);
       assert-signals(<socket-error>, send-bytes(client, "x"),
                      "sending after part of a record is an error");
     end);
end test;

define test test-not-tls ()
  call-with-tcp-pair
    (method (client, peer)
       send-bytes(client, "GET / HTTP/1.1\r\n\r\n");
       assert-signals(<tls-error>, start-tls(peer, make-server-context()),
                      "client that doesn't use TLS is an error");
     end);
end test;

define test test-streams ()
  call-with-tls-pair
    (method (client, peer)
       let in = make(<socket-stream>, socket: peer);
       let out = make(<socket-stream>, socket: client);
       format(out, "%d\n%s", 42, make(<string>, size: 50000, fill: 'z'));
       force-output(out);
       assert-equal("42", read-line(in));
       assert-equal(50000, size(read(in, 50000)));
       assert-false(stream-input-available?(in));
       close(out);
       assert-true(stream-at-end?(in));
     end);
end test;
