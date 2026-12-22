Module: sockets-test-suite

define function check-udp-echo (address :: <string>)
  let server = #f;
  let client = #f;
  block ()
    server := make(<udp-server-socket>, address: address, port: 0);
    client := make(<udp-client-socket>, address: address, port: server.socket-port);
    send-bytes(client, "hello");
    send-bytes(client, "world");
    let (n1, peer-addr, peer-port) = receive-bytes(server);
    assert-equal(5, n1);
    assert-equal(address, peer-addr.address-string);
    assert-true(peer-port > 0);
    let (n2) = receive-bytes(server);
    assert-equal(5, n2);
    assert-equal("helloworld", buffered-string(server),
                 "second datagram is appended at buffer-epos");

    send-bytes(server, "reply", address: peer-addr, port: peer-port);
    let n3 = receive-bytes(client);
    assert-equal(5, n3);
    assert-equal("reply", buffered-string(client));
  cleanup
    client & close(client);
    server & close(server);
  end;
end function;

define test test-udp-echo-ipv4 ()
  check-udp-echo("127.0.0.1");
end test;

define test test-udp-echo-ipv6 ()
  check-udp-echo("::1");
end test;

define test test-udp-receive-timeout ()
  with-socket (server = make(<udp-server-socket>, address: "127.0.0.1", port: 0,
                             timeout: 0.1))
    assert-signals(<socket-timeout-error>, receive-bytes(server),
                   "socket's default timeout");
    assert-signals(<socket-timeout-error>, receive-bytes(server, timeout: 0),
                   "timeout: 0 doesn't wait");
    with-socket (client = make(<udp-client-socket>,
                               address: "127.0.0.1", port: server.socket-port))
      send-bytes(client, "hello");
      let (n) = receive-bytes(server, timeout: 5);
      assert-equal(5, n, "data received before the timeout");
    end;
  end;
end test;

define test test-udp-peek ()
  with-socket (server = make(<udp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<udp-client-socket>,
                             address: "127.0.0.1", port: server.socket-port))
    send-bytes(client, "hello", flags: $msg-eor); // has no effect for UDP
    let (n, address1, port1) = receive-bytes(server, flags: $msg-peek, timeout: 5);
    assert-equal(5, n);
    let (n, address2, port2) = receive-bytes(server, timeout: 5);
    assert-equal(5, n);
    assert-true(address-equal?(address1, address2));
    assert-equal(port1, port2);
    assert-equal("hellohello", buffered-string(server));
  end;
end test;

define test test-udp-host-address ()
  // Connecting to the first address fails because it isn't valid.
  let host = make(<host>, name: "test", addresses: #["1:2", "127.0.0.1"]);
  with-socket (server = make(<udp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<udp-client-socket>, address: host, port: server.socket-port))
    send-bytes(client, "hello");
    let (n) = receive-bytes(server, timeout: 5);
    assert-equal(5, n);
  end;
end test;
