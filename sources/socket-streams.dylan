Module: sockets-impl
Synopsis: Dylan streams (io:streams) on top of client sockets


// A stream that reads from and writes to a connected <client-socket>, so that code
// written for Dylan streams (`read`, `read-line`, `write`, `format`, etc.) works over the
// network.
//
//   with-socket (sock = make(<tcp-client-socket>, address: "example.com", port: 80),
//                stream = make(<socket-stream>, socket: sock))
//     write(stream, "GET / HTTP/1.0\r\n\r\n");
//     read-line(stream)
//   end
//
// Init keywords:
//   socket: - The <client-socket> to use. Required. UDP sockets aren't allowed, since a
//       stream has no way to represent datagram boundaries.
//   element-type: - <byte-character>, the default, or <byte>.
//   direction: - #"input-output", the default, #"input", or #"output".
//   buffer-size: - Size in bytes of each of the input and output buffers.
//   force-output-before-read?: - If true, the default, buffered output is sent before
//       waiting for input, so that the peer isn't left waiting for a request that is
//       still in our buffer. Use #f if one thread reads and another writes, because
//       otherwise both threads might use the output buffer at the same time.
//
// Output is buffered: it is sent when the buffer fills, by `force-output`, by `close`,
// and before waiting for input as described above. Making a stream for a TCP socket turns
// on the socket's $tcp-nodelay option, so that output is then sent without delay.
//
// Closing the stream sends any buffered output (unless `abort?: #t` is passed) and then
// closes the socket, even if sending signals an error.
//
// The socket's timeout, `socket-timeout`, applies each time the stream has to receive or
// send, rather than to a stream operation as a whole. When it expires,
// <socket-timeout-error> is signalled. Other network errors are also signalled as
// instances of <socket-error>. After an error:
//
// * Data that the interrupted read operation had already taken from the stream is lost.
//   (Unlike `receive-line`, which leaves a partial line in the socket's buffer.)
// * The output that was being sent is discarded, because some of it may have been sent
//   and sending it again would duplicate it.
//
// Data that is already in the socket's input buffer when the stream is made is read
// first, so it's possible to switch from `receive-line` (for example) to a stream. The
// reverse isn't true, since the stream may have buffered more than was read from it.
define class <socket-stream> (<general-typed-stream>, <double-buffered-stream>)
  constant slot stream-socket :: <client-socket>,
    required-init-keyword: socket:;
  constant slot force-output-before-read? :: <boolean> = #t,
    init-keyword: force-output-before-read?:;
  keyword direction: = #"input-output";
  keyword element-type: = <byte-character>;
end class;

define method initialize
    (stream :: <socket-stream>, #key buffer-size: bufsiz :: <uint> = *buffer-default-bytes*)
 => ()
  next-method();
  if (instance?(stream.stream-socket, <udp-client-socket>))
    socket-error("can't make a <socket-stream> for %=; UDP is not a stream protocol",
                 stream.stream-socket);
  end;
  if (bufsiz == 0)
    socket-error("the buffer-size: of a <socket-stream> must be at least 1");
  end;
  // Turn off Nagle's algorithm. The stream does its own buffering, so there's little
  // benefit in the OS also delaying small sends. And when output is larger than the
  // buffer, so that it's sent in pieces, the last piece would wait for the peer's delayed
  // ACK of the one before, about 40ms. TCP options don't apply to unix domain sockets.
  let sock = stream.stream-socket;
  if (instance?(sock, <tcp-client-socket>)
        & sock.socket-address.address-family ~== $af-unix)
    socket-option(sock, $tcp-nodelay) := 1;
  end;
  // A missing buffer makes the superclass signal <stream-not-readable> or
  // <stream-not-writable>.
  if (stream.readable?)
    stream.stream-input-buffer := make(<buffer>, size: bufsiz);
  end;
  if (stream.writable?)
    stream.stream-output-buffer := make(<buffer>, size: bufsiz);
  end;
end method;

// --------------------------------------------------------------------------------
// Input

// Called when the input buffer is empty. Waits for more data and returns the refilled
// buffer, or #f at end of input. All reading is built on this.
define method do-next-input-buffer
    (stream :: <socket-stream>, #key wait?, bytes) => (buffer :: false-or(<buffer>))
  ignore(wait?, bytes);
  let sock = stream.stream-socket;
  let from :: <socket-buffer> = sock.socket-input-buffer;
  if (from.available-bytes == 0)
    if (stream.force-output-before-read?)
      force-output(stream);
    end;
    // Make the whole buffer available to receive-bytes.
    from.buffer-bpos := 0;
    from.buffer-epos := 0;
    receive-bytes(sock);
  end;
  let to :: <buffer> = stream.stream-input-buffer;
  let bpos :: <uint> = from.buffer-bpos;
  let nbytes :: <uint> = min(from.available-bytes, to.buffer-size);
  if (nbytes > 0)
    copy-into-buffer!(to, 0, from.buffer-data, start: bpos, end: bpos + nbytes);
    from.buffer-bpos := bpos + nbytes;
    to.buffer-next := 0;
    to.buffer-end := nbytes;
    to
  end
end method;

// This may have to wait for input, since that's the only way to find out whether the peer
// has closed the connection. Use stream-input-available? to avoid waiting.
define method stream-at-end? (stream :: <socket-stream>) => (at-end? :: <boolean>)
  stream.readable? & ~get-input-buffer(stream)
end method;

// Returns #t if reading an element wouldn't wait, which includes at end of input.
define method stream-input-available?
    (stream :: <socket-stream>) => (available? :: <boolean>)
  if (stream.readable?)
    let buf :: <buffer> = stream.stream-input-buffer;
    buf.buffer-next < buf.buffer-end
      | wait-for-socket(stream.stream-socket, timeout: 0)
  end
end method;

// --------------------------------------------------------------------------------
// Output

// Send everything in the output buffer. All writing is built on this.
define method do-force-output-buffers (stream :: <socket-stream>) => ()
  let buf :: <buffer> = stream.stream-output-buffer;
  let bpos = buf.buffer-start;
  let epos = buf.buffer-end;
  // Empty the buffer first so that if send-bytes signals an error the data isn't sent
  // again later, for example by close.
  buf.buffer-start := 0;
  buf.buffer-next := 0;
  buf.buffer-end := 0;
  buf.buffer-dirty? := #f;
  if (epos > bpos)
    send-bytes(stream.stream-socket, buf, start: bpos, end: epos);
  end;
end method;

define method force-output
    (stream :: <socket-stream>, #key synchronize? :: <boolean>) => ()
  ignore(synchronize?);         // There's no way to wait for the peer to receive it.
  if (stream.writable?)
    force-output-buffers(stream);
  end;
end method;

define method synchronize-output (stream :: <socket-stream>) => ()
  force-output(stream);
end method;

define method close (stream :: <socket-stream>, #key abort? :: <boolean>) => ()
  if (stream.stream-open?)
    block ()
      unless (abort?)
        force-output(stream);
      end;
    cleanup
      next-method();
      close(stream.stream-socket, abort?: abort?);
    end;
  end;
end method;
