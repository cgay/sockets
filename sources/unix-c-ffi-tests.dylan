Module: sockets-test-suite


define test test-<sockaddr-in> ()
  let address = make(<sockaddr-in*>);
  assert-equal(16, size-of(<sockaddr-in>));
end test;

define test test-<sockaddr-in6> ()
  let address = make(<sockaddr-in6*>);
  assert-equal(24, size-of(<sockaddr-in6>));
end test;

define test test-c-socket ()
  let sock = #f;
  block ()
    sock := c-socket($af-inet, $sock-stream, $protocol-unspecified);
    assert-false(sock == -1);
  cleanup
    sock & c-close(sock);
  end;
  // How can we force c-socket to return an error code and verify it?
end test;

define test test-c-bind ()
  let sock :: <integer> = -1;
  block ()
    sock := c-socket($af-inet, $sock-stream, $protocol-unspecified);
    assert-false(sock == -1);

    let in-addr = something;
    let bind-status = c-bind(sock, addr, addr-length);
    assert-false(bind-status == -1);

    let status = c-listen(sock, 0);
    assert-equal(0, status);
  cleanup
    sock & c-close(sock);
  end;
end test;

define test test-c-listen ()
  let sock :: <integer> = -1;
  block ()
    sock := c-socket($af-inet, $sock-stream, $protocol-unspecified);
    assert-false(sock == -1);
    let status = c-listen(sock, 0);
    assert-equal(0, status);
  cleanup
    sock & c-close(sock);
  end;
end test;
