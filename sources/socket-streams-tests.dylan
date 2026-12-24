Module: sockets-test-suite

// Like call-with-tcp-pair but the client end is a <socket-stream>, made with `initargs`.
// Calls `fn(stream, peer)`.
define function call-with-stream-and-peer (fn :: <function>, #rest initargs)
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0),
               client = make(<tcp-client-socket>,
                             address: "127.0.0.1", port: server.socket-port),
               peer = accept(server))
    // Don't hang if there's a bug.
    client.socket-timeout := 10;
    peer.socket-timeout := 10;
    with-socket (stream = apply(make, <socket-stream>, socket: client, initargs))
      fn(stream, peer);
    end;
  end;
end function;

define test test-stream-read-line ()
  call-with-stream-and-peer(method (stream, peer)
    send-bytes(peer, "one\r\ntwo\n\nlast");
    shutdown(peer, #"output");
    let (line, newline?) = read-line(stream);
    assert-equal("one", line);
    assert-true(newline?);
    assert-equal("two", read-line(stream));
    assert-equal("", read-line(stream));
    let (line, newline?) = read-line(stream);
    assert-equal("last", line);
    assert-false(newline?);
    assert-equal(#"eof", read-line(stream, on-end-of-stream: #"eof"));
    assert-signals(<end-of-stream-error>, read-line(stream));
  end);
end test;

define test test-stream-read-elements ()
  call-with-stream-and-peer(method (stream, peer)
    send-bytes(peer, "abcdefghij");
    shutdown(peer, #"output");
    assert-false(stream-at-end?(stream));
    assert-equal('a', peek(stream));
    assert-equal('a', read-element(stream));
    assert-equal("bcd", read(stream, 3));
    let string = make(<byte-string>, size: 5, fill: '-');
    assert-equal(2, read-into!(stream, 2, string, start: 1));
    assert-equal("-ef--", string);
    assert-equal("g", read-to(stream, 'h'));
    assert-equal("ij", read-to-end(stream));
    assert-true(stream-at-end?(stream));
    assert-equal(#f, read-element(stream, on-end-of-stream: #f));
    assert-signals(<end-of-stream-error>, read-element(stream));
  end);
end test;

define test test-stream-incomplete-read ()
  call-with-stream-and-peer(method (stream, peer)
    send-bytes(peer, "abc");
    shutdown(peer, #"output");
    assert-signals(<incomplete-read-error>, read(stream, 4));
  end);
end test;

define test test-stream-write ()
  call-with-stream-and-peer(method (stream, peer)
    write(stream, "abc");
    write-element(stream, 'd');
    write-line(stream, "e");
    format(stream, "%d-%s\n", 42, "x");
    assert-false(wait-for-socket(peer, timeout: 0.1), "output is buffered");
    force-output(stream);
    assert-equal("abcde", receive-line(peer));
    assert-equal("42-x", receive-line(peer));
    write(stream, "-again-", start: 1, end: 6);
    synchronize-output(stream);
    receive-bytes(peer);
    assert-equal("again", buffered-string(peer), "earlier output isn't sent again");
  end);
end test;

define test test-stream-byte-elements ()
  call-with-stream-and-peer(method (stream, peer)
    assert-equal(<byte>, stream-element-type(stream));
    let bytes = as(<byte-vector>, #[0, 13, 10, 127, 128, 255]);
    write(stream, bytes);
    write-element(stream, 7);
    force-output(stream);
    assert-equal(7, receive-bytes(peer, count: 7));
    let buf = peer.socket-input-buffer;
    assert-equal(#[0, 13, 10, 127, 128, 255, 7],
                 as(<simple-object-vector>,
                    copy-sequence(buf.buffer-data, start: buf.buffer-bpos,
                                  end: buf.buffer-epos)));
    send-bytes(peer, bytes);
    assert-equal(0, read-element(stream));
    let rest = read(stream, 5);
    assert-instance?(<byte-vector>, rest);
    assert-equal(#[13, 10, 127, 128, 255], as(<simple-object-vector>, rest));
  end,
  element-type: <byte>);
end test;

// Data larger than the buffers, in both directions, with contents that would show any
// lost, repeated, or reordered data.
define function check-large-transfer (#rest initargs)
  apply(call-with-stream-and-peer,
        method (stream, peer)
          let nbytes = 50_000;
          let data = make(<byte-string>, size: nbytes);
          for (i from 0 below nbytes)
            data[i] := as(<character>, 32 + modulo(i * 7 + floor/(i, 251), 90));
          end;
          write(stream, data);
          force-output(stream);
          assert-equal(nbytes, receive-bytes(peer, count: nbytes));
          assert-true(data = buffered-string(peer), "peer received the same data");
          send-bytes(peer, data);
          assert-true(data = read(stream, nbytes), "stream received the same data");
        end,
        initargs);
end function;

define test test-stream-large-transfer ()
  check-large-transfer();
  check-large-transfer(buffer-size: 1);
  check-large-transfer(buffer-size: 20_000);
end test;

define test test-stream-line-crosses-buffers ()
  call-with-stream-and-peer(method (stream, peer)
    // The CR is the last byte in one buffer and the LF is the first in the next.
    send-bytes(peer, "0123456\r\nabc\n");
    assert-equal("0123456", read-line(stream));
    assert-equal("abc", read-line(stream));
  end,
  buffer-size: 8);
end test;

define test test-stream-uses-socket-input-buffer ()
  call-with-stream-and-peer(method (stream, peer)
    send-bytes(peer, "one\ntwo\n");
    assert-equal("one", receive-line(stream.stream-socket));
    assert-true(stream-input-available?(stream), "data is in the socket's buffer");
    assert-equal("two", read-line(stream));
  end);
end test;

define test test-stream-force-output-before-read ()
  call-with-stream-and-peer(method (stream, peer)
    write(stream, "request\n");
    stream.stream-socket.socket-timeout := 0.1;
    assert-signals(<socket-timeout-error>, read-line(stream));
    assert-equal("request", receive-line(peer), "output sent before waiting for input");
  end);
  call-with-stream-and-peer(method (stream, peer)
    write(stream, "request\n");
    stream.stream-socket.socket-timeout := 0.1;
    assert-signals(<socket-timeout-error>, read-line(stream));
    assert-false(wait-for-socket(peer, timeout: 0.1), "output not sent");
  end,
  force-output-before-read?: #f);
end test;

define test test-stream-input-available ()
  call-with-stream-and-peer(method (stream, peer)
    assert-false(stream-input-available?(stream), "nothing to read");
    send-bytes(peer, "ab");
    assert-true(wait-for-socket(stream.stream-socket, timeout: 5));
    assert-true(stream-input-available?(stream), "data to receive");
    assert-equal('a', read-element(stream));
    assert-true(stream-input-available?(stream), "data in the stream's buffer");
    assert-equal('b', read-element(stream));
    assert-false(stream-input-available?(stream), "all data was read");
    shutdown(peer, #"output");
    assert-true(wait-for-socket(stream.stream-socket, timeout: 5));
    assert-true(stream-input-available?(stream), "end of input");
    assert-true(stream-at-end?(stream));
  end);
end test;

define test test-stream-read-after-timeout ()
  call-with-stream-and-peer(method (stream, peer)
    stream.stream-socket.socket-timeout := 0.1;
    assert-signals(<socket-timeout-error>, read-element(stream));
    stream.stream-socket.socket-timeout := 10;
    send-bytes(peer, "ok\n");
    assert-equal("ok", read-line(stream), "the stream still works after a timeout");
  end);
end test;

define test test-stream-write-timeout ()
  call-with-stream-and-peer(method (stream, peer)
    let sock = stream.stream-socket;
    sock.socket-timeout := 0.1;
    // The peer never reads.
    assert-signals(<socket-timeout-error>,
                   write(stream, make(<byte-string>, size: 10_000_000, fill: 'x')));
    // The data that couldn't be sent was discarded so there's nothing to wait for.
    assert-no-errors(close(stream));
    assert-false(socket-descriptor(sock, error?: #f));
  end);
end test;

define test test-stream-close ()
  call-with-stream-and-peer(method (stream, peer)
    assert-true(stream-open?(stream));
    write(stream, "bye");
    close(stream);
    assert-false(stream-open?(stream));
    assert-false(socket-descriptor(stream.stream-socket, error?: #f),
                 "closing the stream closes the socket");
    let (line, newline?) = receive-line(peer);
    assert-equal("bye", line, "close sends buffered output");
    assert-false(newline?, "then end of input");
    assert-no-errors(close(stream), "closing a closed stream does nothing");
    assert-no-errors(force-output(stream));
    assert-false(stream-input-available?(stream));
    assert-signals(<stream-closed-error>, write(stream, "x"));
    assert-signals(<stream-closed-error>, read-element(stream));
    assert-signals(<stream-closed-error>, read-line(stream));
  end);
end test;

define test test-stream-close-abort ()
  call-with-stream-and-peer(method (stream, peer)
    write(stream, "never mind");
    close(stream, abort?: #t);
    assert-false(socket-descriptor(stream.stream-socket, error?: #f));
    assert-equal(0, receive-bytes(peer), "buffered output was discarded");
  end);
end test;

define test test-stream-close-with-send-error ()
  call-with-stream-and-peer(method (stream, peer)
    let sock = stream.stream-socket;
    shutdown(sock, #"output");  // makes send fail
    write(stream, "x");
    assert-signals(<connection-reset-error>, close(stream));
    assert-false(stream-open?(stream));
    assert-false(socket-descriptor(sock, error?: #f), "socket closed despite the error");
  end);
end test;

define test test-stream-direction ()
  call-with-stream-and-peer(method (stream, peer)
    assert-signals(<stream-not-writable>, write(stream, "x"));
    send-bytes(peer, "a");
    assert-equal('a', read-element(stream));
  end,
  direction: #"input");
  call-with-stream-and-peer(method (stream, peer)
    assert-signals(<stream-not-readable>, read-element(stream));
    assert-false(stream-at-end?(stream));
    write(stream, "a\n");
    force-output(stream);
    assert-equal("a", receive-line(peer));
  end,
  direction: #"output");
end test;

define test test-stream-invalid-init-args ()
  with-socket (sock = make(<udp-client-socket>, address: "127.0.0.1", port: 9))
    assert-signals(<socket-error>, make(<socket-stream>, socket: sock));
  end;
  call-with-stream-and-peer(method (stream, peer)
    assert-signals(<socket-error>,
                   make(<socket-stream>, socket: stream.stream-socket, buffer-size: 0));
  end);
end test;

define test test-stream-sets-nodelay ()
  call-with-stream-and-peer(method (stream, peer)
    assert-true(socket-option(stream.stream-socket, $tcp-nodelay) ~= 0);
  end);
end test;
