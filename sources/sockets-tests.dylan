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

define constant $all-platforms    = #[#"linux", #"darwin", #"freebsd"];
define constant $linux-and-darwin = #[#"linux", #"darwin"];
define constant $bsd-platforms    = #[#"darwin", #"freebsd"];
define constant $darwin           = #[#"darwin"];

// The name of each socket option, the option, and a value to set it to, or #f to only get its
// value. The last element is the values of $os-name for the platforms that have the option.
// On Linux $so-debug can only be set by a privileged user and $so-sndlowat can't be set.
define constant $tcp-socket-options
  = vector(vector("$so-broadcast",          $so-broadcast,           1,    $all-platforms),
           vector("$so-debug",              $so-debug,               #f,   $all-platforms),
           vector("$so-dontroute",          $so-dontroute,           1,    $all-platforms),
           vector("$so-error",              $so-error,               #f,   $all-platforms),
           vector("$so-keepalive",          $so-keepalive,           1,    $all-platforms),
           vector("$so-linger",             $so-linger,              5,    $all-platforms),
           vector("$so-linger-sec",         $so-linger-sec,          5,    $darwin),
           vector("$so-oobinline",          $so-oobinline,           1,    $all-platforms),
           vector("$so-rcvbuf",             $so-rcvbuf,              8192, $all-platforms),
           vector("$so-rcvlowat",           $so-rcvlowat,            2,    $all-platforms),
           vector("$so-rcvtimeo",           $so-rcvtimeo,            1.5,  $all-platforms),
           vector("$so-reuseaddr",          $so-reuseaddr,           1,    $all-platforms),
           vector("$so-sndbuf",             $so-sndbuf,              8192, $all-platforms),
           vector("$so-sndlowat",           $so-sndlowat,            #f,   $all-platforms),
           vector("$so-sndtimeo",           $so-sndtimeo,            1.5,  $all-platforms),
           vector("$so-type",               $so-type,                #f,   $all-platforms),
           vector("$tcp-nodelay",           $tcp-nodelay,            1,    $all-platforms),
           vector("$tcp-maxseg",            $tcp-maxseg,             300,  $all-platforms),
           vector("$tcp-keepidle",          $tcp-keepidle,           100,  $all-platforms),
           vector("$tcp-keepintvl",         $tcp-keepintvl,          10,   $all-platforms),
           vector("$tcp-keepcnt",           $tcp-keepcnt,            5,    $all-platforms),
           vector("$tcp-notsent-lowat",     $tcp-notsent-lowat,      4096, $linux-and-darwin),
           vector("$tcp-nopush",            $tcp-nopush,             1,    $bsd-platforms),
           vector("$tcp-noopt",             $tcp-noopt,              1,    $bsd-platforms),
           vector("$tcp-keepalive",         $tcp-keepalive,          100,  $darwin),
           vector("$tcp-connectiontimeout", $tcp-connectiontimeout,  10,   $darwin),
           vector("$tcp-connection-info",   $tcp-connection-info,    #f,   $darwin),
           vector("$tcp-enable-ecn",        $tcp-enable-ecn,         1,    $darwin),
           vector("$tcp-sendmoreacks",      $tcp-sendmoreacks,       1,    $darwin),
           vector("$tcp-rxt",               $tcp-rxt,                10,   $darwin),
           vector("$tcp-rxt-findrop",       $tcp-rxt-findrop,        1,    $darwin),
           vector("$persist-timeout",       $persist-timeout,        10,   $darwin));

// Check that `option` can be set to `value` on a new socket, or if `value` is #f that it has
// a value. If this platform isn't one of `platforms` check that using it is an error.
define function check-socket-option
    (socket-type :: <integer>, name :: <string>, option, value, platforms :: <sequence>)
 => ()
  let fd = socket($af-inet, socket-type, $af-unspec);
  block ()
    if (~member?($os-name, platforms))
      assert-signals(<socket-error>, socket-option(fd, option), "%s: get", name);
      assert-signals(<socket-error>, socket-option(fd, option) := 1, "%s: set", name);
    elseif (~value)
      assert-instance?(<integer>, socket-option(fd, option), "%s: get", name);
    else
      assert-no-errors(socket-option(fd, option) := value, "%s: set", name);
      let new = socket-option(fd, option);
      if (value == 1)
        // For an on/off option macOS returns a bit mask rather than 1.
        assert-true(new ~= 0, "%s: is on", name);
        socket-option(fd, option) := 0;
        assert-equal(0, socket-option(fd, option), "%s: is off", name);
      elseif (option == $so-rcvbuf | option == $so-sndbuf)
        assert-true(new >= value, "%s: %= >= %=", name, new, value);
      else
        assert-true(new = value, "%s: %= = %=", name, new, value);
      end;
    end;
  cleanup
    c-close(fd);
  end;
end function;

define test test-tcp-socket-options ()
  for (item in $tcp-socket-options)
    check-socket-option($sock-stream, item[0], item[1], item[2], item[3]);
  end;
end test;

define test test-udp-socket-options ()
  check-socket-option($sock-dgram, "$udp-nocksum", $udp-nocksum, 1, $darwin);
end test;

define test test-server-socket-options ()
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<tcp-client-socket>,
                             address: "127.0.0.1", port: server.socket-port))
    if ($os-name == #"darwin")
      // macOS defines SO_ACCEPTCONN but getsockopt doesn't support it.
      assert-signals(<socket-error>, socket-option(server, $so-acceptconn));
    else
      assert-true(socket-option(server, $so-acceptconn) ~= 0, "server is listening");
      assert-equal(0, socket-option(client, $so-acceptconn), "client is not listening");
    end;
    assert-signals(<socket-error>, socket-option(server, $so-acceptconn) := 0, "read-only");
    assert-true(socket-option(server, $so-reuseaddr) ~= 0, "on by default");
    assert-equal(0, socket-option(client, $so-reuseaddr), "off by default for clients");
    // macOS only allows this option on a socket that is listening. FreeBSD doesn't allow it
    // at all unless the administrator has enabled it.
    if ($os-name ~== #"freebsd")
      socket-option(server, $tcp-fastopen) := 1;
      assert-equal(1, socket-option(server, $tcp-fastopen));
    end;
  end;
end test;

define test test-socket-classes ()
  assert-true(subtype?(<client-socket>, <socket>));
  assert-true(subtype?(<server-socket>, <socket>));
  for (class in list(<tcp-client-socket>, <udp-client-socket>,
                     <unix-client-socket>, <unix-datagram-client-socket>))
    assert-true(subtype?(class, <client-socket>));
  end;
  for (class in list(<tcp-server-socket>, <udp-server-socket>,
                     <unix-server-socket>, <unix-datagram-server-socket>))
    assert-true(subtype?(class, <server-socket>));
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

define function make-mock-socket (#rest input) => (sock :: <mock-socket>)
  make(<mock-socket>, pending-input: as(<list>, input))
end function;

define test test-eol-rules ()
  local method lines (rule)
          let sock = make-mock-socket("a\nb\r\nc");
          let lines = make(<stretchy-vector>);
          iterate loop ()
            let (line, newline?) = receive-line(sock, eol-rule: rule);
            add!(lines, line);
            newline? & loop();
          end;
          as(<list>, lines)
        end;
  assert-equal(#("a", "b", "c"), lines($crlf-or-lf));
  assert-equal(#("a", "b\r", "c"), lines($lf-only));
  assert-equal(#("a\nb", "c"), lines($crlf-only));
end test;

define test test-receive-line-bounds ()
  let sock = make-mock-socket("one\r\ntw", "o\nthree");
  let buf = sock.socket-input-buffer;
  local method next-line (#rest args)
          let (data, bpos, epos, newline?) = apply(receive-line-bounds, sock, args);
          assert-true(data == buf.buffer-data, "the data is not copied");
          let line = make(<byte-string>, size: epos - bpos);
          copy-bytes(line, 0, data, bpos, epos - bpos);
          values(line, newline?)
        end;
  let (line, newline?) = next-line();
  assert-equal("one", line);
  assert-true(newline?);
  assert-equal(5, buf.buffer-bpos, "the line and its line ending were consumed");
  let (line, newline?) = next-line(eol-rule: $lf-only);
  assert-equal("two", line);
  assert-true(newline?);
  let (line, newline?) = next-line();
  assert-equal("three", line);
  assert-false(newline?);
  assert-equal(buf.buffer-epos, buf.buffer-bpos);
end test;

define test test-socket-buffer-setters ()
  let sock = make-mock-socket("56");
  let buf = sock.socket-input-buffer;
  assert-equal(0, buf.buffer-bpos);
  assert-equal(0, buf.buffer-epos);
  let data = make(<byte-vector>, size: 10, fill: 0);
  copy-bytes(data, 0, "01234", 0, 5);
  buf.buffer-data := data;
  buf.buffer-epos := 5;
  buf.buffer-bpos := 3;
  assert-true(buf.buffer-data == data);
  assert-equal(as(<integer>, '3'), receive-byte(sock), "starts at buffer-bpos");
  assert-equal(4, buf.buffer-bpos);
  receive-bytes(sock);
  assert-equal(7, buf.buffer-epos, "new data is added at buffer-epos");
  assert-equal("456", receive-line(sock));
end test;

define test test-timeout-type ()
  for (timeout in list(#f, 0, 5, 0.5, 0.5d0))
    assert-instance?(<timeout>, timeout);
  end;
  assert-false(instance?("5", <timeout>));
  assert-false(instance?(#t, <timeout>));
end test;
