Module: sockets-test-suite
Synopsis: Tests for the posix-sockets module


// Many of these functions are also tested indirectly, by the tests for the sockets module.

// Call fn(fd) with the descriptor of a new socket, and close it afterward.
define function call-with-descriptor
    (family :: <integer>, type :: <integer>, fn :: <function>)
  let fd = socket(family, type, $af-unspec);
  block ()
    fn(fd)
  cleanup
    c-close(fd);
  end
end function;

define test test-posix-constants ()
  let families = list($af-unspec, $af-unix, $af-inet, $af-inet6);
  assert-equal(4, remove-duplicates(families).size);
  assert-equal(0, $af-unspec);
  let types = list($sock-stream, $sock-dgram, $sock-raw, $sock-seqpacket);
  assert-equal(4, remove-duplicates(types).size);
  assert-true($somaxconn >= 128);
  let events = list($pollin, $pollpri, $pollout, $pollerr, $pollhup, $pollnval);
  assert-equal(events.size, remove-duplicates(events).size);
  assert-equal(list(0, 1, 2), list($shut-rd, $shut-wr, $shut-rdwr));
end test;

define test test-inet-pton-and-ntop ()
  for (item in list(vector($af-inet, "127.0.0.1", 4, "127.0.0.1"),
                    vector($af-inet6, "0:0::1", 16, "::1")))
    let (family, string, size, canonical) = apply(values, item);
    with-stack-structure (storage :: <sockaddr-storage*>)
      let bytes = pointer-cast(<c-char*>, storage);
      inet-pton(make(<socket-address>, string: string), bytes);
      assert-equal(1, pointer-value(bytes, index: size - 1), "last byte of %s", string);
      assert-equal(canonical, inet-ntop(family, bytes));

      // The C functions
      with-c-string (c-string = string)
        assert-equal(1, c-inet-pton(family, c-string, bytes));
      end;
      with-c-string (c-string = "junk")
        assert-equal(0, c-inet-pton(family, c-string, bytes));
      end;
      with-c-string (c-string = string)
        assert-equal(-1, c-inet-pton(12345, c-string, bytes), "unknown family");
      end;
      with-c-string (buffer = make(<byte-string>, size: 50, fill: '\0'))
        assert-false(null-pointer?(c-inet-ntop(family, bytes, buffer, 50)));
        assert-equal(canonical, as(<byte-string>, buffer));
        assert-true(null-pointer?(c-inet-ntop(family, bytes, buffer, 2)), "buffer too small");
      end;
    end;
  end;
  with-stack-structure (storage :: <sockaddr-storage*>)
    assert-signals(<invalid-ip-address>,
                   inet-pton(make(<ipv4-address>, string: "1.2.3.4.5"),
                             pointer-cast(<c-char*>, storage)));
  end;
end test;

define test test-byte-order ()
  for (n in #[0, 1, 80, 256, 65535])
    assert-equal(n, c-ntohs(c-htons(n)));
  end;
  // Whichever order the machine uses, these are the same in both.
  assert-equal(#x0101, c-htons(#x0101));
  assert-true(member?(c-htons(1), #[1, 256]));
end test;

define test test-c-getaddrinfo ()
  with-stack-structure (hints :: <addrinfo*>)
    clear-memory!(hints, size-of(<addrinfo>));
    hints.ai-flags := 0;
    hints.ai-family := $af-inet;
    hints.ai-socktype := $sock-stream;
    hints.ai-protocol := 0;
    with-stack-structure (infos :: <addrinfo**>)
      let status = with-c-string (host = "127.0.0.1")
                     with-c-string (service = "80")
                       c-getaddrinfo(host, service, hints, infos)
                     end
                   end;
      assert-equal(0, status);
      let info = pointer-value(infos);
      assert-equal($af-inet, info.ai-family);
      assert-equal($sock-stream, info.ai-socktype);
      assert-instance?(<integer>, info.ai-flags);
      assert-instance?(<integer>, info.ai-protocol);
      assert-true(null-pointer?(info.ai-canonname), "canonical name wasn't requested");
      assert-true(null-pointer?(info.ai-next), "only one result");
      let (addr, port)
        = sockaddr-address-and-port(pointer-cast(<sockaddr-storage*>, info.ai-addr),
                                    info.ai-addrlen);
      assert-equal("127.0.0.1", addr.address-string);
      assert-equal(80, port);
      c-freeaddrinfo(info);

      let status = with-c-string (host = "127.0.0.1")
                     with-c-string (service = "no-such-service")
                       c-getaddrinfo(host, service, hints, infos)
                     end
                   end;
      assert-true(status ~= 0);
      assert-false(empty?(as(<byte-string>, c-gai-strerror(status))));
    end;
  end;
end test;

define test test-get-address-info ()
  let infos = get-address-info("127.0.0.1", "80",
                               family-hint: $af-inet, socktype-hint: $sock-stream);
  assert-equal(#["127.0.0.1"],
               map-as(<vector>, compose(address-string, address-info-socket-address), infos));
  // Linux signals an error, but macOS converts the address to IPv6.
  let infos = block ()
                get-address-info("127.0.0.1", "80", family-hint: $af-inet6);
              exception (<address-lookup-error>)
                #[]
              end;
  assert-true(every?(compose(rcurry(instance?, <ipv6-address>), address-info-socket-address),
                     infos),
              "hints are used");
end test;

define test test-low-level-tcp ()
  call-with-descriptor($af-inet, $sock-stream, method (server-fd)
    let addr = make(<socket-address>, string: "127.0.0.1");
    bind(server-fd, addr, 0);
    listen(server-fd, backlog: 5);
    let (_, port) = host-and-port(server-fd);
    assert-signals(<socket-timeout-error>, posix-accept(server-fd, timeout: 0));
    call-with-descriptor($af-inet, $sock-stream, method (client-fd)
      assert-false(descriptor-nonblocking?(client-fd), "blocking by default");
      connect(client-fd, addr, port, timeout: 5);
      assert-false(descriptor-nonblocking?(client-fd), "connect restores blocking mode");
      let (peer-fd, peer-addr, peer-port) = posix-accept(server-fd, timeout: 5);
      block ()
        let (client-addr, client-port) = host-and-port(client-fd);
        assert-true(address-equal?(client-addr, peer-addr));
        assert-equal(client-port, peer-port);
        send-bytes(client-fd, "hello");
        shutdown(client-fd, #"output");
        let buf = make(<socket-buffer>);
        assert-equal(5, receive-bytes(peer-fd, buffer: buf, count: 5, timeout: 5));
        assert-equal(0, receive-bytes(peer-fd, buffer: buf, timeout: 5));
      cleanup
        c-close(peer-fd);
      end;
    end);
  end);
end test;

define test test-low-level-errors ()
  assert-signals(<socket-error>, socket(12345, $sock-stream, 0));
  call-with-descriptor($af-inet, $sock-dgram, method (fd)
    assert-signals(<socket-error>, listen(fd), "UDP sockets can't listen");
  end);
  call-with-descriptor($af-inet, $sock-stream, method (fd)
    let addr = make(<socket-address>, string: "127.0.0.1");
    bind(fd, addr, 0);
    assert-signals(<socket-error>, bind(fd, addr, 0), "already bound");
  end);
end test;

define test test-descriptor-nonblocking ()
  call-with-descriptor($af-inet, $sock-stream, method (fd)
    descriptor-nonblocking?(fd) := #t;
    assert-true(descriptor-nonblocking?(fd));
    descriptor-nonblocking?(fd) := #f;
    assert-false(descriptor-nonblocking?(fd));
  end);
  assert-signals(<socket-error>, descriptor-nonblocking?(-1));
end test;

// Use only the C functions to make a connection and transfer data.
define test test-c-tcp-functions ()
  let localhost = make(<socket-address>, string: "127.0.0.1");
  let (server-fd, client-fd, peer-fd) = values(#f, #f, #f);
  block ()
    server-fd := c-socket($af-inet, $sock-stream, 0);
    assert-true(server-fd >= 0);
    let addr-size = with-sockaddr (sockaddr, pointer-type = localhost, 0)
                      let size = size-of(referenced-type(pointer-type));
                      assert-equal(0, c-bind(server-fd, sockaddr, size));
                      size
                    end;
    assert-equal(0, c-listen(server-fd, 5));
    let port = with-stack-structure (storage :: <sockaddr-storage*>)
                 with-stack-structure (len :: <c-unsigned-int*>)
                   pointer-value(len) := size-of(<sockaddr-storage>);
                   assert-equal(0, c-getsockname(server-fd, storage, len));
                   let (addr, port) = sockaddr-address-and-port(storage, pointer-value(len));
                   assert-true(address-equal?(addr, localhost));
                   port
                 end
               end;

    client-fd := c-socket($af-inet, $sock-stream, 0);
    with-sockaddr (sockaddr, pointer-type = localhost, port)
      assert-equal(0, c-connect(client-fd, sockaddr, addr-size));
    end;
    with-stack-structure (storage :: <sockaddr-storage*>)
      with-stack-structure (len :: <c-unsigned-int*>)
        pointer-value(len) := size-of(<sockaddr-storage>);
        peer-fd := c-accept(server-fd, storage, len);
        assert-true(peer-fd >= 0);
        let (addr) = sockaddr-address-and-port(storage, pointer-value(len));
        assert-true(address-equal?(addr, localhost));
      end;
    end;

    let output = "hello";
    with-object-byte-storage (address = output)
      assert-equal(5, c-send(client-fd, address, 5, 0));
    end;
    let input = make(<byte-string>, size: 5, fill: '-');
    with-object-byte-storage (address = input)
      assert-equal(5, c-recv(peer-fd, address, 5, $msg-waitall));
    end;
    assert-equal("hello", input);
    assert-equal(0, c-shutdown(client-fd, $shut-wr));
    with-object-byte-storage (address = input)
      assert-equal(0, c-recv(peer-fd, address, 5, 0), "end of input");
    end;
  cleanup
    peer-fd & c-close(peer-fd);
    client-fd & c-close(client-fd);
    server-fd & c-close(server-fd);
  end;
end test;

define test test-c-udp-functions ()
  let localhost = make(<socket-address>, string: "127.0.0.1");
  call-with-descriptor($af-inet, $sock-dgram, method (server-fd)
    bind(server-fd, localhost, 0);
    let (_, server-port) = host-and-port(server-fd);
    call-with-descriptor($af-inet, $sock-dgram, method (client-fd)
      with-sockaddr (sockaddr, pointer-type = localhost, server-port)
        with-object-byte-storage (address = "hi")
          assert-equal(2, c-sendto(client-fd, address, 2, 0,
                                   sockaddr, size-of(referenced-type(pointer-type))));
        end;
      end;
      let (_, client-port) = host-and-port(client-fd);
      let input = make(<byte-string>, size: 10, fill: '-');
      with-stack-structure (storage :: <sockaddr-storage*>)
        with-stack-structure (len :: <c-unsigned-int*>)
          pointer-value(len) := size-of(<sockaddr-storage>);
          assert-true(wait-for-socket(server-fd, timeout: 5));
          with-object-byte-storage (address = input)
            assert-equal(2, c-recvfrom(server-fd, address, 10, 0,
                                       pointer-cast(<sockaddr*>, storage), len));
          end;
          let (addr, port) = sockaddr-address-and-port(storage, pointer-value(len));
          assert-true(address-equal?(addr, localhost));
          assert-equal(client-port, port);
        end;
      end;
      assert-equal("hi--------", input);
    end);
  end);
end test;

define test test-c-socket-options ()
  let sol-socket = iff($os-name == #"linux", 1, #xffff);
  let so-keepalive = iff($os-name == #"linux", 9, 8);
  call-with-descriptor($af-inet, $sock-stream, method (fd)
    with-stack-structure (value :: <c-int*>)
      with-stack-structure (len :: <c-unsigned-int*>)
        pointer-value(value) := 1;
        assert-equal(0, c-setsockopt(fd, sol-socket, so-keepalive, value, size-of(<c-int>)));
        pointer-value(value) := 0;
        pointer-value(len) := size-of(<c-int>);
        assert-equal(0, c-getsockopt(fd, sol-socket, so-keepalive, value, len));
        assert-true(pointer-value(value) ~= 0);
        assert-equal(size-of(<c-int>), pointer-value(len));
      end;
    end;
  end);
end test;

define test test-c-poll ()
  call-with-tcp-pair("127.0.0.1", method (client, peer, close-client)
    with-stack-structure (fds :: <pollfd*>, element-count: 2)
      for (sock in vector(client, peer), i from 0)
        let pfd = pointer-value-address(fds, index: i);
        pfd.pollfd-fd := sock.socket-descriptor;
        pfd.pollfd-events := $pollin;
        pfd.pollfd-revents := 0;
      end;
      assert-equal(0, c-poll(fds, 2, 0), "neither is ready");
      send-bytes(client, "x");
      assert-equal(1, c-poll(fds, 2, 5000));
      let client-pfd = pointer-value-address(fds, index: 0);
      let peer-pfd = pointer-value-address(fds, index: 1);
      assert-equal(client.socket-descriptor, client-pfd.pollfd-fd);
      assert-equal($pollin, peer-pfd.pollfd-events);
      assert-equal(0, client-pfd.pollfd-revents);
      assert-equal($pollin, logand(peer-pfd.pollfd-revents, $pollin));
    end;
    assert-true(size-of(<pollfd>) == 8);
  end);
end test;

define test test-errno ()
  c-clear-errno();
  assert-equal(0, c-errno());
  assert-equal(-1, c-close(-1));
  let errno = c-errno();
  assert-equal(9, errno, "EBADF is the same on all platforms");
  let buffer = make(<byte-string>, size: 100, fill: '\0');
  assert-equal(0, c-strerror-r(errno, buffer, buffer.size));
  assert-true(buffer[0] ~= '\0', "there is a message: %=", buffer);
  assert-true(c-strerror-r(errno, buffer, 2) ~= 0, "buffer too small");
  c-clear-errno();
  assert-equal(0, c-errno());
end test;

define test test-with-sockaddr ()
  for (item in list(vector("127.0.0.1", $af-inet, 80),
                    vector("::1", $af-inet6, 443),
                    vector("/tmp/x", $af-unix, 0)))
    let (string, family, port) = apply(values, item);
    let addr = make(<socket-address>, string: string);
    let (new-addr, new-port)
      = with-sockaddr (sockaddr, pointer-type = addr, port)
          assert-instance?(pointer-type, sockaddr);
          sockaddr-address-and-port(pointer-cast(<sockaddr-storage*>, sockaddr),
                                    size-of(referenced-type(pointer-type)))
        end;
    assert-true(address-equal?(addr, new-addr), string);
    assert-equal(family, new-addr.address-family);
    assert-equal(port, new-port);
  end;
end test;
