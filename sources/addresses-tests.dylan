Module: sockets-test-suite


// This is the only test that needs Internet access. It doesn't check for a particular address
// because that can change.
define test test-resolve-host ()
  let addrs = resolve-host("opendylan.org");
  assert-false(addrs.empty?);
  assert-true(every?(rcurry(instance?, <ip-address>), addrs));
  let strings = map(address-string, addrs);
  assert-equal(strings.size, remove-duplicates(strings, test: \=).size, "no duplicates");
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
  for (string in #["127.0.0.1", "::1"])
    let addrs = resolve-host(string);
    assert-equal(list(string), map-as(<list>, address-string, addrs));
    assert-instance?(<ip-address>, addrs[0]);
  end;
  // Addresses that aren't valid are treated as host names, which don't exist.
  for (string in #["1:2", "256.0.0.1"])
    assert-signals(<socket-error>, resolve-host(string), "resolve %=", string);
  end;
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

define test test-ip-addresses ()
  let v4 = make(<socket-address>, string: "127.0.0.1");
  assert-instance?(<ipv4-address>, v4);
  assert-equal("127.0.0.1", v4.address-string);
  assert-equal("127.0.0.1", as(<string>, v4));
  assert-equal("127.0.0.1:80", host-port-string(v4, 80));
  let v6 = make(<socket-address>, string: "::1");
  assert-instance?(<ipv6-address>, v6);
  assert-equal("::1", v6.address-string);
  assert-false(v6.address-zone);
  assert-equal("[::1]:80", host-port-string(v6, 80));
  assert-instance?(<ipv4-address>, make(<ip-address>, string: "127.0.0.1"));
  assert-instance?(<ipv6-address>, make(<ip-address>, string: "::1"));
end test;

define test test-address-zone ()
  let addr = make(<ipv6-address>, string: "fe80::1", zone: "eth0");
  assert-equal("eth0", addr.address-zone);
  assert-equal("fe80::1", addr.address-string);
  assert-equal("[fe80::1%eth0]:80", host-port-string(addr, 80));
  // Make a new string so that the zones are equal but not identical.
  assert-true(address-equal?(addr, make(<ipv6-address>, string: "fe80::1",
                                        zone: concatenate("eth", "0"))));
  assert-false(address-equal?(addr, make(<ipv6-address>, string: "fe80::1")));
  assert-false(address-equal?(addr, make(<ipv6-address>, string: "fe80::1", zone: "lo")));
end test;

define test test-address-zone-in-string ()
  let addr = make(<socket-address>, string: "fe80::1%eth0");
  assert-instance?(<ipv6-address>, addr);
  assert-equal("fe80::1", addr.address-string);
  assert-equal("eth0", addr.address-zone);
  assert-equal("fe80::1%eth0", as(<string>, addr));
  assert-equal("::1", as(<string>, make(<ipv6-address>, string: "::1")));
  assert-true(address-equal?(addr, make(<ipv6-address>, string: "fe80::1", zone: "eth0")));
  assert-equal("eth0", make(<ipv6-address>, string: "fe80::1%eth0", zone: "eth0").address-zone);
  assert-signals(<invalid-ip-address>, make(<ipv6-address>, string: "fe80::1%"));
  assert-signals(<invalid-ip-address>,
                 make(<ipv6-address>, string: "fe80::1%eth0", zone: "lo"));
end test;

// Return a link-local address of this machine, with its zone, or #f if there isn't one or we
// don't know how to find it.
define function link-local-address () => (address :: false-or(<string>))
  select ($os-name)
    #"darwin", #"freebsd" =>
      "fe80::1%lo0";            // always present
    #"linux" =>
      // Each line has the address as 32 hex digits, interface number, prefix length, scope,
      // flags, and interface name.
      block (return)
        with-open-file (stream = "/proc/net/if_inet6")
          while (#t)
            let line = read-line(stream);
            if (copy-sequence(line, end: 4) = "fe80")
              let groups = map(method (i) copy-sequence(line, start: i, end: i + 4) end,
                               range(from: 0, below: 32, by: 4));
              let zone = last(split(line, ' '));
              return(concatenate(join(groups, ":"), "%", zone));
            end;
          end;
        end;
      exception (<end-of-stream-error>)
        #f
      exception (<file-system-error>)
        #f                      // no IPv6
      end;
    otherwise =>
      #f;
  end
end function;

define test test-link-local-address
    (when: method ()
             values(link-local-address() ~= #f, "this machine has no link-local address")
           end)
  let string = link-local-address();
  let zone = as(<socket-address>, string).address-zone;
  with-socket (server = make(<tcp-server-socket>, address: string, port: 0),
               client = make(<tcp-client-socket>,
                             address: string, port: server.socket-port, timeout: 5))
    let (peer, peer-address) = accept(server, timeout: 5);
    with-socket (peer = peer)
      assert-equal(zone, peer-address.address-zone, "accept returns the zone");
      assert-equal(zone, host-and-port(client).address-zone);
    end;
  end;
  let addresses = resolve-host(string);
  assert-equal(1, addresses.size);
  assert-equal(zone, addresses[0].address-zone, "resolve-host returns the zone");
end test;

define test test-unknown-zone ()
  assert-signals(<socket-error>,
                 make(<tcp-client-socket>, address: "fe80::1%no-such-if", port: 80));
end test;

define test test-address-equal? ()
  local method addr (string) make(<socket-address>, string: string) end;
  assert-true(address-equal?(addr("127.0.0.1"), addr("127.0.0.1")));
  assert-false(address-equal?(addr("127.0.0.1"), addr("127.0.0.2")));
  assert-true(address-equal?(addr("::1"), addr("::1")));
  assert-false(address-equal?(addr("::1"), addr("::2")));
  assert-true(address-equal?(addr("::1"), addr("0:0:0:0:0:0:0:1")));
  assert-true(address-equal?(addr("2001:DB8::a"), addr("2001:0db8:0::000A")));
  assert-true(address-equal?(addr("::ffff:1.2.3.4"), addr("::ffff:102:304")));
  assert-false(address-equal?(addr("::1%a"), addr("0::1%b")));
  assert-false(address-equal?(addr("1:2"), addr("1:3")), "invalid addresses");
  assert-false(address-equal?(addr("/a"), addr("/b")));
  assert-false(address-equal?(addr("127.0.0.1"), addr("::1")), "different classes");
  local method host (name, #rest addresses)
          make(<host>, name: name, addresses: addresses)
        end;
  assert-true(address-equal?(host("a", "127.0.0.1", "::1"), host("a", "::1", "127.0.0.1")),
              "the order of a host's addresses doesn't matter");
  assert-true(address-equal?(host("a", "::1", "::2"), host("a", "0::2", "0::1")));
  assert-false(address-equal?(host("a", "::1"), host("b", "::1")));
  assert-false(address-equal?(host("a", "::1"), host("a", "::1", "127.0.0.1")));
end test;

define test test-address-family ()
  assert-equal($af-inet, address-family(make(<ipv4-address>, string: "127.0.0.1")));
  assert-equal($af-inet6, address-family(make(<ipv6-address>, string: "::1")));
  assert-equal($af-unix, address-family(make(<unix-address>, string: "/tmp/x")));
  assert-equal($af-inet6,
               address-family(make(<host>, name: "a", addresses: #["::1", "127.0.0.1"])),
               "a host uses its first address");
end test;

define test test-wildcard-address? ()
  assert-true(wildcard-address?(make(<ipv4-address>, string: "0.0.0.0")));
  assert-true(wildcard-address?(make(<ipv6-address>, string: "::")));
  assert-true(wildcard-address?(make(<ipv6-address>, string: "0:0:0:0:0:0:0:0")));
  assert-false(wildcard-address?(make(<ipv6-address>, string: "1:2")), "invalid address");
  assert-false(wildcard-address?(make(<ipv4-address>, string: "127.0.0.1")));
  assert-false(wildcard-address?(make(<ipv6-address>, string: "::1")));
  assert-false(wildcard-address?(make(<unix-address>, string: "/tmp/x")));
end test;

define test test-invalid-ip-address ()
  assert-signals(<invalid-ip-address>, make(<ip-address>, string: "/tmp/x"));
  assert-signals(<invalid-ip-address>, make(<ip-address>, string: "localhost"));
  // These look enough like IP addresses to make one, but the OS rejects them.
  for (string in #["1.2.3.4.5", "256.0.0.1", "1:2"])
    assert-signals(<invalid-ip-address>,
                   make(<tcp-client-socket>, address: string, port: 80), string);
    assert-signals(<invalid-ip-address>,
                   make(<udp-server-socket>, address: string, port: 0), string);
  end;
end test;
