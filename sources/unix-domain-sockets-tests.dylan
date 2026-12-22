Module: sockets-test-suite

// Call `fn` with a pathname in a new, empty directory, and delete the directory afterward.
// The path is kept short because the OS limits the length of socket paths.
define function call-with-socket-path (fn :: <function>)
  let dir = make-socket-directory();
  block ()
    fn(concatenate(dir, "/s"));
  cleanup
    delete-directory(as(<directory-locator>, dir), recursive?: #t);
  end;
end function;

define variable *directory-counter* :: <integer> = 0;

define function make-socket-directory () => (dir :: <string>)
  *directory-counter* := *directory-counter* + 1;
  let name = format-to-string("sockets-test-%d-%d",
                              current-process-id(), *directory-counter*);
  create-directory(temp-directory(), name);
  as(<string>, file-locator(temp-directory(), name))
end function;

// Like call-with-tcp-pair, but for <unix-server-socket> and <unix-client-socket>.
define function call-with-unix-pair (fn :: <function>)
  call-with-socket-path(method (path)
    with-socket (server = make(<unix-server-socket>, address: path),
                 client = make(<unix-client-socket>, address: path),
                 peer = accept(server, timeout: 10))
      client.socket-timeout := 10;
      peer.socket-timeout := 10;
      fn(client, peer);
    end;
  end);
end function;

// --------------------------------------------------------------------------------
// Stream sockets

define test test-unix-send-and-receive ()
  call-with-unix-pair(method (client, peer)
    send-bytes(client, "one\r\ntwo\nlast");
    shutdown(client, #"output");
    assert-equal("one", receive-line(peer));
    assert-equal("two", receive-line(peer));
    assert-equal("last", receive-line(peer));
    assert-equal(0, receive-bytes(peer), "end of input");
    send-bytes(peer, "reply\n");
    assert-equal("reply", receive-line(client));
  end);
end test;

define test test-unix-accept-peer-address ()
  call-with-socket-path(method (path)
    with-socket (server = make(<unix-server-socket>, address: path),
                 client = make(<unix-client-socket>, address: path))
      let (peer, addr, port) = accept(server, timeout: 10);
      with-socket (peer = peer)
        assert-instance?(<unix-client-socket>, peer);
        assert-instance?(<unix-address>, addr);
        assert-equal("", addr.address-string, "client is unnamed");
        assert-equal("[unnamed]", host-port-string(addr, port));
        assert-equal(0, port);
        assert-equal(path, host-and-port(server).address-string);
        assert-equal(path, host-and-port(peer).address-string);
      end;
    end;
  end);
end test;

define test test-unix-socket-stream ()
  call-with-unix-pair(method (client, peer)
    with-socket (stream = make(<socket-stream>, socket: client),
                 peer-stream = make(<socket-stream>, socket: peer))
      write(stream, "hello\n");
      force-output(stream);
      assert-equal("hello", read-line(peer-stream));
      write(peer-stream, "goodbye\n");
      close(peer-stream);
      assert-equal("goodbye", read-line(stream));
      assert-true(stream-at-end?(stream));
    end;
  end);
end test;

// The buffers are too small for the data, so both ends have to wait for each other.
define test test-unix-large-transfer ()
  call-with-unix-pair(method (client, peer)
    let nbytes = 1_000_000;
    let sender = make(<thread>,
                      function: method ()
                                  send-bytes(client,
                                             make(<byte-string>, size: nbytes, fill: 'x'));
                                  shutdown(client, #"output");
                                end);
    let buf = peer.socket-input-buffer;
    let total = iterate loop (total = 0)
                  let n = receive-bytes(peer);
                  buf.buffer-bpos := buf.buffer-epos;
                  iff(n == 0, total, loop(total + n))
                end;
    join-thread(sender);
    assert-equal(nbytes, total);
  end);
end test;

define test test-unix-timeouts ()
  call-with-socket-path(method (path)
    with-socket (server = make(<unix-server-socket>, address: path, timeout: 0.1))
      assert-signals(<socket-timeout-error>, accept(server));
      with-socket (client = make(<unix-client-socket>, address: path),
                   peer = accept(server))
        assert-signals(<socket-timeout-error>, receive-bytes(client, timeout: 0.1));
      end;
    end;
  end);
end test;

define function linux? () => (linux? :: <boolean>, reason :: <string>)
  values($os-name == #"linux", "Linux only")
end function;

// Make clients until the server's listen queue is full. Adds the clients to `clients` and
// returns the error that says that the queue is full, or #f if that didn't happen. It's a
// timeout on Linux, but macOS refuses the connection.
define function fill-listen-queue
    (path :: <string>, clients :: <stretchy-vector>) => (err :: false-or(<socket-error>))
  block ()
    for (i from 0 below 100)
      add!(clients, make(<unix-client-socket>, address: path, timeout: 0.1));
    end;
    #f
  exception (err :: type-union(<socket-timeout-error>, <connection-refused-error>))
    err
  end
end function;

define test test-unix-connect-waits-for-listen-queue (when: linux?)
  call-with-socket-path(method (path)
    with-socket (server = make(<unix-server-socket>, address: path, backlog: 1))
      let clients = make(<stretchy-vector>);
      block ()
        assert-instance?(<socket-timeout-error>, fill-listen-queue(path, clients),
                         "times out if the queue stays full");
        // With no timeout, connecting waits until there's room in the queue.
        let accepter = make(<thread>,
                            function: method ()
                                        sleep(0.2);
                                        accept(server, timeout: 10)
                                      end);
        assert-no-errors(add!(clients, make(<unix-client-socket>, address: path)));
        let (_, peer) = join-thread(accepter);
        close(peer);
      cleanup
        do(close, clients);
      end;
    end;
  end);
end test;

// --------------------------------------------------------------------------------
// Addresses

define test test-unix-socket-addresses ()
  call-with-socket-path(method (path)
    let locator = as(<file-locator>, path);
    with-socket (server = make(<unix-server-socket>, address: locator),
                 client = make(<unix-client-socket>, address: as(<unix-address>, path)))
      assert-equal(path, server.socket-address.address-string, "locator as address");
    end;
    // Not ASCII
    let path = concatenate(path, "\<c3>\<a9>");
    with-socket (server = make(<unix-server-socket>, address: path))
      assert-equal(path, host-and-port(server).address-string);
    end;
  end);
  assert-signals(<socket-error>,
                 make(<unix-client-socket>, address: make(<ipv4-address>, string: "127.0.0.1")));
  assert-signals(<socket-error>, make(<unix-client-socket>, address: ""));
  assert-signals(<socket-error>, make(<unix-client-socket>, address: "/tmp/a\0b"));
end test;

// A string without a slash is a pathname, not a host name.
define test test-unix-relative-path ()
  call-with-socket-path(method (path)
    let saved = working-directory();
    block ()
      working-directory() := as(<file-locator>, path).locator-directory;
      with-socket (server = make(<unix-server-socket>, address: "s"),
                   client = make(<unix-client-socket>, address: "s"))
        assert-equal("s", host-and-port(server).address-string);
        assert-true(file-exists?(path));
      end;
    cleanup
      working-directory() := saved;
    end;
  end);
end test;

define test test-unix-path-length ()
  call-with-socket-path(method (path)
    // The limit, not counting the terminating NUL, is 107 on Linux and 103 elsewhere.
    let limit = iff($os-name == #"linux", 107, 103);
    let longest = concatenate(path, make(<byte-string>, size: limit - path.size, fill: 'x'));
    with-socket (server = make(<unix-server-socket>, address: longest))
      assert-equal(longest, host-and-port(server).address-string);
    end;
    assert-signals(<socket-error>,
                   make(<unix-server-socket>, address: concatenate(longest, "x")));
  end);
end test;

define test test-unix-abstract-address (when: linux?)
  let name = format-to-string("\0sockets-test-%d", current-process-id());
  with-socket (server = make(<unix-datagram-server-socket>, address: name),
               client = make(<unix-datagram-client-socket>, address: name,
                             local-address: concatenate(name, "-client")))
    assert-equal(name, host-and-port(server).address-string);
    send-bytes(client, "hello");
    let (n, addr, port) = receive-bytes(server, timeout: 10);
    assert-equal(concatenate(name, "-client"), addr.address-string);
    assert-equal('@', host-port-string(addr, port)[1]);
    send-bytes(server, "reply", address: addr);
    assert-equal(5, receive-bytes(client, timeout: 10));
  end;
end test;

// --------------------------------------------------------------------------------
// Socket files

define test test-unix-close-deletes-file ()
  call-with-socket-path(method (path)
    let server = make(<unix-server-socket>, address: path);
    with-socket (client = make(<unix-client-socket>, address: path))
      let peer = accept(server, timeout: 10);
      assert-true(file-exists?(path));
      close(peer);
      assert-true(file-exists?(path), "closing the accepted socket leaves the file");
    end;
    assert-true(file-exists?(path), "closing the client leaves the file");
    close(server);
    assert-false(file-exists?(path), "closing the server deletes the file");
    assert-no-errors(close(server));

    // If something else has replaced the file, leave it alone.
    let server1 = make(<unix-server-socket>, address: path);
    delete-file(path);
    with-socket (server2 = make(<unix-server-socket>, address: path))
      close(server1);
      assert-true(file-exists?(path), "another server's file is not deleted");
    end;
  end);
end test;

// Bind and close a socket with the low-level API, which leaves the file behind, as if a
// server had been killed.
define function make-stale-file (path :: <string>, socket-type :: <integer>)
  let fd = socket($af-unix, socket-type, $af-unspec);
  bind(fd, as(<unix-address>, path), #f);
  c-close(fd);
end function;

define test test-unix-remove-stale-file ()
  call-with-socket-path(method (path)
    make-stale-file(path, $sock-stream);
    assert-signals(<connection-refused-error>, make(<unix-client-socket>, address: path));
    assert-signals(<address-in-use-error>, make(<unix-server-socket>, address: path),
                   "stale file is not removed by default");
    assert-true(file-exists?(path), "failing to bind doesn't delete the file");
    with-socket (server = make(<unix-server-socket>, address: path, remove-stale-file?: #t),
                 client = make(<unix-client-socket>, address: path))
      assert-signals(<address-in-use-error>,
                     make(<unix-server-socket>, address: path, remove-stale-file?: #t),
                     "a live server's file is not removed");
      assert-true(file-exists?(path));
    end;

    make-stale-file(path, $sock-dgram);
    with-socket (server = make(<unix-datagram-server-socket>, address: path,
                               remove-stale-file?: #t))
      assert-signals(<address-in-use-error>,
                     make(<unix-datagram-server-socket>, address: path,
                          remove-stale-file?: #t));
    end;

    with-open-file (stream = path, direction: #"output")
      write(stream, "precious data");
    end;
    assert-signals(<address-in-use-error>,
                   make(<unix-server-socket>, address: path, remove-stale-file?: #t));
    assert-true(file-exists?(path), "a file that isn't a socket is not removed");
  end);
end test;

// A server with a full listen queue is busy, not gone.
define test test-unix-busy-server-is-not-stale ()
  call-with-socket-path(method (path)
    with-socket (server = make(<unix-server-socket>, address: path, backlog: 1))
      let clients = make(<stretchy-vector>);
      block ()
        assert-true(fill-listen-queue(path, clients), "listen queue is full");
        assert-true(clients.size > 0);
        assert-signals(<address-in-use-error>,
                       make(<unix-server-socket>, address: path, remove-stale-file?: #t));
        assert-true(file-exists?(path));
      cleanup
        do(close, clients);
      end;
    end;
  end);
end test;

// A server that has bound its socket but isn't listening yet refuses connections, but it
// isn't gone either.
define test test-unix-starting-server-is-not-stale ()
  call-with-socket-path(method (path)
    let fd = socket($af-unix, $sock-stream, $af-unspec);
    block ()
      bind(fd, as(<unix-address>, path), #f);
      for (class in list(<unix-server-socket>, <unix-datagram-server-socket>))
        assert-signals(<address-in-use-error>,
                       make(class, address: path, remove-stale-file?: #t));
      end;
      assert-true(file-exists?(path));
    cleanup
      c-close(fd);
    end;
  end);
end test;

// --------------------------------------------------------------------------------
// Datagram sockets

define test test-unix-datagram-echo ()
  call-with-socket-path(method (path)
    let client-path = concatenate(path, "-client");
    with-socket (server = make(<unix-datagram-server-socket>, address: path),
                 client = make(<unix-datagram-client-socket>, address: path,
                               local-address: client-path))
      send-bytes(client, "hello");
      send-bytes(client, "world");
      let (n, peer-addr, peer-port) = receive-bytes(server, timeout: 10);
      assert-equal(5, n, "receives one datagram at a time");
      assert-instance?(<unix-address>, peer-addr);
      assert-equal(client-path, peer-addr.address-string);
      assert-equal(0, peer-port);
      receive-bytes(server, timeout: 10);
      assert-equal("helloworld", buffered-string(server));
      send-bytes(server, "reply", address: peer-addr, port: peer-port);
      assert-equal(5, receive-bytes(client, timeout: 10));
      assert-equal("reply", buffered-string(client));
      assert-signals(<socket-error>, make(<socket-stream>, socket: client));
    end;
    assert-false(file-exists?(path));
    assert-false(file-exists?(client-path), "close deletes the client's file");
  end);
end test;

define test test-unix-datagram-unnamed-client ()
  call-with-socket-path(method (path)
    with-socket (server = make(<unix-datagram-server-socket>, address: path),
                 client = make(<unix-datagram-client-socket>, address: path))
      send-bytes(client, "hello");
      let (n, peer-addr) = receive-bytes(server, timeout: 10);
      assert-equal(5, n);
      assert-equal("", peer-addr.address-string);
      assert-signals(<socket-error>, send-bytes(server, "reply", address: peer-addr));
    end;
  end);
end test;

// When the receiver doesn't keep up, sending waits rather than losing data.
define test test-unix-datagram-send-waits ()
  call-with-socket-path(method (path)
    let client-path = concatenate(path, "-client");
    with-socket (server = make(<unix-datagram-server-socket>, address: path),
                 client = make(<unix-datagram-client-socket>, address: path,
                               local-address: client-path))
      let addr = as(<unix-address>, client-path);
      let sent = 0;
      assert-signals(<socket-timeout-error>,
                     for (i from 0 below 100_000)
                       send-bytes(client, "x", timeout: 0.1);
                       sent := sent + 1;
                     end,
                     "connected");
      // Without a timeout the library doesn't poll before sending, so this is different.
      let receiver = make(<thread>,
                          function: method ()
                                      sleep(0.1);
                                      for (i from 0 to sent)
                                        receive-bytes(server, timeout: 10);
                                      end
                                    end);
      assert-no-errors(send-bytes(client, "y"), "connected, with no timeout");
      join-thread(receiver);
      assert-equal(sent + 1, buffered-string(server).size);
      let count = 0;
      assert-signals(<socket-timeout-error>,
                     for (i from 0 below 100_000)
                       send-bytes(server, "x", address: addr, timeout: 0.1);
                       count := count + 1;
                     end,
                     "with a destination address");
      let receiver = make(<thread>,
                          function: method ()
                                      sleep(0.1);
                                      for (i from 0 to count)
                                        receive-bytes(client, timeout: 10);
                                      end
                                    end);
      assert-no-errors(send-bytes(server, "y", address: addr));
      join-thread(receiver);
      let received = buffered-string(client);
      assert-equal(count + 1, received.size);
      assert-equal('y', received[count]);
    end;
  end);
end test;

// The TCP and UDP classes reject a <unix-address> and say which class to use instead.
define test test-unix-address-with-ip-classes ()
  call-with-socket-path(method (path)
    for (class in list(<tcp-server-socket>, <tcp-client-socket>,
                       <udp-server-socket>, <udp-client-socket>),
         alternative in #["<unix-server-socket>", "<unix-client-socket>",
                          "<unix-datagram-server-socket>",
                          "<unix-datagram-client-socket>"])
      for (address in list(path, as(<unix-address>, path)))
        let message = block ()
                        close(make(class, address: address, port: 0));
                        "no error"
                      exception (err :: <socket-error>)
                        condition-to-string(err)
                      end;
        assert-true(subsequence-position(message, alternative),
                    "message %= contains %=", message, alternative);
      end;
      assert-false(file-exists?(path), "no file was created");
    end;
  end);
end test;
