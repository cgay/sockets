Module: sockets-test-suite


define test test-resolve-host ()
  let host = resolve-host("opendylan.org");
  assert-equal(#["38.123.137.201"], map(address-string, host.host-addresses));
end test;

define test test-resolve-localhost ()
  let host = resolve-host("localhost");
  assert-instance?(<host-address>, host);
  assert-false(empty?(host.host-addresses));
  let strings = map(address-string, host.host-addresses);
  // These days do ALL machines have IPv6 addresses, at least locally?
  // I guess we'll find out.
  assert-true(member?("127.0.0.1", strings, test: \=)
                & member?("::1", strings, test: \=))
end test;

define test test-resolve-address ()
  let host = resolve-host("127.0.0.1");
  assert-instance?(<host-address>, host);
  assert-false(empty?(host.host-addresses));
  let strings = map(address-string, host.host-addresses);
  assert-true(member?("127.0.0.1", strings, test: \=))
end test;
