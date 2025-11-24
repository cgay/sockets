Module: sockets-test-suite

define test test-socket-option ()
  let sock-fd = #f;
  block ()
    // We use the low-level API here to avoid attempting to make any connection.
    sock-fd := socket($af-inet, $sock-stream, $af-unspec);

    let receive-buffer-size = socket-option(sock-fd, $so-rcvbuf);
    assert-true(receive-buffer-size > 0);
    socket-option(sock-fd, $so-rcvbuf) := 123;
    assert-equal(123, socket-option(sock-fd, $so-rcvbuf),
                 "socket-option-setter works for integers");

    // TODO: set a 'struct timeval' option like SO_RCVTIMEO
    // TODO: set a 'struct linger' option like SO_LINGER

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
