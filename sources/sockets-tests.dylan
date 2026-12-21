Module: sockets-test-suite

define test test-socket-option ()
  let sock-fd = #f;
  block ()
    // We use the low-level API here to avoid attempting to make any connection.
    sock-fd := socket($af-inet, $sock-stream, $af-unspec);

    let receive-buffer-size = socket-option(sock-fd, $so-rcvbuf);
    assert-true(receive-buffer-size > 0);
    // Linux doubles the requested value (to allow for bookkeeping overhead) and
    // enforces a minimum, so only check that it is at least what we asked for.
    socket-option(sock-fd, $so-rcvbuf) := 65536;
    assert-true(socket-option(sock-fd, $so-rcvbuf) >= 65536,
                "socket-option-setter works for integers");

    assert-false(socket-option(sock-fd, $so-rcvtimeo), "no receive timeout by default");
    socket-option(sock-fd, $so-rcvtimeo) := 1.5;
    assert-equal(1.5d0, socket-option(sock-fd, $so-rcvtimeo), "timeval option");
    socket-option(sock-fd, $so-rcvtimeo) := #f;
    assert-false(socket-option(sock-fd, $so-rcvtimeo), "timeval option cleared");
    assert-signals(<socket-error>, socket-option(sock-fd, $so-rcvtimeo) := -1);
    assert-signals(<socket-error>, socket-option(sock-fd, $so-rcvtimeo) := "x");

    assert-false(socket-option(sock-fd, $so-linger), "linger is off by default");
    socket-option(sock-fd, $so-linger) := 5;
    assert-equal(5, socket-option(sock-fd, $so-linger), "linger option");
    socket-option(sock-fd, $so-linger) := #f;
    assert-false(socket-option(sock-fd, $so-linger), "linger option cleared");
    assert-signals(<socket-error>, socket-option(sock-fd, $so-linger) := 1.5);
    assert-signals(<socket-error>, socket-option(sock-fd, $so-rcvbuf) := #f,
                   "integer option rejects a non-integer");

    assert-equal($SOCK-STREAM, socket-option(sock-fd, $SO-TYPE));
    assert-signals(<socket-error>, socket-option(sock-fd, $SO-TYPE) := $SOCK-DGRAM,
                   "setting a read-only option signals socket error");
    assert-equal($SOCK-STREAM, socket-option(sock-fd, $SO-TYPE));

    assert-equal(0, socket-option(sock-fd, $tcp-nodelay));
    socket-option(sock-fd, $tcp-nodelay) := 1;
    // There is no guarantee that getsockopt will return 1 here; on macOS it's 4.
    assert-true(0 < socket-option(sock-fd, $tcp-nodelay),
                "can enable a TCP-level option");
  cleanup
    sock-fd & c-close(sock-fd);
  end;
end test;

define test test-port-zero-tcp ()
  let tcp-sock = #f;
  block ()
    tcp-sock := make(<tcp-server-socket>, address: "0.0.0.0", port: 0);
    assert-true(0 < tcp-sock.socket-port,
                "'port: 0' automatically assigns a non-zero port (TCP)");
  cleanup
    tcp-sock & close(tcp-sock);
  end;
end test;

define test test-port-zero-udp ()
  let udp-sock = #f;
  block ()
    udp-sock := make(<udp-server-socket>, address: "::", port: 0);
    assert-true(0 < udp-sock.socket-port,
                "'port: 0' automatically assigns a non-zero port (UDP)");
  cleanup
    udp-sock & close(udp-sock);
  end;
end test;

define class <mock-socket> (<socket>)
  // List of byte vectors or strings, each of which will be used as input data by
  // receive-bytes(<mock-socket>).
  slot pending-input :: <list>, required-init-keyword: pending-input:;
end class;

define method make
    (class == <mock-socket>, #rest initargs, #key address, descriptor)
 => (sock :: <mock-socket>)
  apply(next-method, class,
        descriptor: descriptor | 54321,
        address: address | "127.0.0.1",
        initargs)
end method;

define method receive-bytes
    (sock :: <mock-socket>, #key count, buffer, timeout)
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  count & error("<mock-socket> does not yet support the count: option to receive-bytes");
  let buf = sock.socket-input-buffer;
  let pending = sock.pending-input;
  if (pending.empty?)
    0
  else
    let bytes = pending.head;
    let data = buf.buffer-data;
    let epos = buf.buffer-epos;
    let avail = data.size - epos;
    let len = min(bytes.size, avail);
    copy-bytes(buf.buffer-data, epos, bytes, 0, len);
    inc!(buf.buffer-epos, len);
    if (avail < bytes.size)
      // Didn't use all of this chunk so just drop the part we used.
      pending.head := copy-sequence(bytes, start: avail)
    else
      sock.pending-input := pending.tail;
    end;
    len
  end
end method;

define test test-receive-line ()
  // By using a very small buffer we are testing (at a minimum):
  // - Buffer required to grow in size.
  // - Line that crosses receive-bytes calls
  // - No newline at end of data
  let chunk1 = "one one\ntwo\nthr";
  let chunk2 = "ee\nfour";
  let sock = make(<mock-socket>,
                  input-buffer: make(<socket-buffer>,
                                     data: make(<byte-vector>, size: 5, fill: 0)),
                  pending-input: list(chunk1, chunk2));
  let buf = sock.socket-input-buffer;
  assert-equal(5, buf.size);

  let (line1, newline1?) = receive-line(sock);
  assert-equal("one one", line1);
  assert-true(buf.size > 9);
  assert-equal("one one\n".size, buf.buffer-bpos,
               "bpos points to beginning of next line");
  // We can't really assert anything about buffer-epos here without making brittle
  // assumptions about buffer growth, so skip it.
  assert-true(newline1?);

  let (line2, newline2?) = receive-line(sock);
  assert-equal("two", line2);
  assert-true(newline2?);

  // For the next line, the second chunk had to be read into the buffer. We don't know if
  // the buffer grew or data was moved to the beginning. We could set a buffer max size
  // to make the test more specific, but for now this'll do.

  let (line3, newline3?) = receive-line(sock);
  assert-equal("three", line3);
  assert-true(newline3?);

  let (line4, newline4?) = receive-line(sock);
  assert-equal("four", line4);
  assert-false(newline4?);
end test;
