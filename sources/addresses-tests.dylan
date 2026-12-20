Module: sockets-test-suite


define test test-resolve-host ()
  let addrs = resolve-host("opendylan.org");
  assert-equal(#["195.179.193.248"], map(address-string, addrs));
end test;

define test test-resolve-localhost ()
  let addrs = resolve-host("localhost");
  assert-false(addrs.empty?);
  let strings = map(address-string, addrs);
  assert-true(member?("127.0.0.1", strings, test: \=));
  // These days do ALL machines have IPv6 addresses, at least locally?
  // I guess we'll find out.
  assert-true(member?("::1", strings, test: \=));
end test;

define test test-resolve-address ()
  let addrs = resolve-host("127.0.0.1");
  assert-false(addrs.empty?);
  let strings = map(address-string, addrs);
  assert-true(member?("127.0.0.1", strings, test: \=));
end test;

// The .invalid TLD is reserved (RFC 6761) and is guaranteed never to resolve.
define constant $unresolvable-name = "no-such-host.invalid";

define test test-resolve-host-failure ()
  assert-signals(<socket-error>, resolve-host($unresolvable-name));
  assert-signals(<socket-error>, make(<host>, name: $unresolvable-name));
  assert-signals(<socket-error>, as(<socket-address>, $unresolvable-name));
  // The error message should say which name failed.
  let message
    = block ()
        resolve-host($unresolvable-name);
        #f
      exception (err :: <socket-error>)
        condition-to-string(err)
      end;
  assert-true(message & subsequence-position(message, $unresolvable-name),
              "message %= contains %=", message, $unresolvable-name);
end test;

define test test-resolve-host-not-found-error ()
  let err = block ()
              resolve-host($unresolvable-name);
              #f
            exception (err :: <address-lookup-error>)
              err
            end;
  assert-instance?(<host-not-found-error>, err);
  assert-instance?(<integer>, err & err.address-lookup-error-status);
  assert-false(err & err.socket-error-errno, "getaddrinfo errors have no errno");
end test;

define test test-get-address-info-null-host ()
  // A #f hostname is passed to getaddrinfo as NULL, which means loopback.
  let infos = get-address-info(#f, "80");
  assert-false(infos.empty?);
  let strings = map(compose(address-string, address-info-socket-address), infos);
  assert-true(every?(rcurry(member?, #["127.0.0.1", "::1"], test: \=), strings),
              "addresses %= are all loopback", strings);
end test;

define test test-unix-address ()
  let path = "/tmp/some.sock";
  let addr = make(<socket-address>, string: path);
  assert-instance?(<unix-address>, addr);
  assert-equal(path, addr.address-string);
  assert-equal("[/tmp/some.sock]", host-port-string(addr, 0));
  assert-equal(path, as(<unix-address>, path).address-string);
  assert-true(address-equal?(addr, make(<unix-address>, string: path)));

end test;

define test test-host-address ()
  let addr = make(<socket-address>, string: "localhost");
  assert-instance?(<host>, addr);
  assert-equal("localhost", addr.address-string);
  assert-equal("localhost", addr.host-name);
  assert-false(addr.host-addresses.empty?);
  assert-true(every?(rcurry(instance?, <ip-address>), addr.host-addresses));
  assert-equal("localhost", as(<socket-address>, "localhost").host-name);
  assert-equal("localhost", make(<host>, name: "localhost").address-string);
  assert-signals(<socket-error>, make(<host>, name: "nowhere", addresses: #[]));
end test;
