Module: stream-benchmark
Synopsis: Compare the throughput of <socket-stream> and Open Dylan's network library

// Usage: stream-benchmark [testworks options] [-O name=value ...]
//
// The timing is done by testworks benchmarks, and after the normal testworks report the
// median throughput of each pair of benchmarks is displayed. These values may be set with
// the testworks -O option:
//
//   megabytes    - Megabytes (10^6 bytes) to transfer in each iteration.
//   iterations   - Number of times to repeat each transfer.
//   chunk-size   - Number of bytes in each call to `write` or `read-into!`.
//   buffer-size  - Size of the stream buffers in the *-same-buffers benchmarks.
//
// In every benchmark the stream is connected, over the loopback interface, to a peer in
// another thread. The peer is the same for both libraries: it uses send-bytes and
// receive-bytes with a large buffer so that it takes as little of the time as possible.
// Only the transfer is timed, not making or closing the connection.
//
// There are two versions of each benchmark:
//
//   *-default-buffers - What you get if you don't specify a buffer size: 1024 bytes for
//       the network library and 4096 bytes for <socket-stream>.
//   *-same-buffers    - Both use the same buffer size, so they make the same number of
//       system calls and the difference is due to the libraries themselves.
//
// Nagle's algorithm is turned off for both libraries. <socket-stream> always does that,
// but the network library only does it if asked.

define constant $default-options :: <string-table>
  = begin
      let t = make(<string-table>);
      t["megabytes"]   := 200;
      t["iterations"]  := 10;
      t["chunk-size"]  := 8192;
      t["buffer-size"] := 8192;
      t
    end;

define function integer-option
    (runner :: <test-runner>, name :: <string>) => (value :: <integer>)
  let string = element(runner.runner-options, name, default: #f);
  let value = if (string)
                string-to-integer(string, default: 0)
              else
                $default-options[name]
              end;
  if (value < 1)
    usage-error("the value of the %s option must be a positive integer, got %=",
                name, string);
  end;
  value
end function;

define function bytes-per-iteration
    (runner :: <test-runner>) => (nbytes :: <integer>)
  integer-option(runner, "megabytes") * 1_000_000
end function;

// --------------------------------------------------------------------------------
// The peer

define constant $peer-buffer-size = 256 * 1024;

// Receive exactly `nbytes` bytes. Returns #f if the connection was closed instead.
define function receive-all
    (peer :: <tcp-client-socket>, buf :: <socket-buffer>, nbytes :: <integer>)
 => (received? :: <boolean>)
  iterate loop (remaining :: <integer> = nbytes)
    if (remaining <= 0)
      #t
    else
      // Discard what was received before and make the whole buffer available.
      buf.buffer-bpos := 0;
      buf.buffer-epos := 0;
      let n = receive-bytes(peer.socket-descriptor, buffer: buf);
      n > 0 & loop(remaining - n)
    end
  end
end function;

// For write benchmarks. Receive `nbytes` and then send one byte to say they all arrived.
define function serve-writer
    (peer :: <tcp-client-socket>, buf :: <socket-buffer>, nbytes :: <integer>) => ()
  while (receive-all(peer, buf, nbytes))
    send-bytes(peer, buf.buffer-data, end: 1);
  end;
end function;

// For read benchmarks. Wait for a one byte request and then send `nbytes`.
define function serve-reader
    (peer :: <tcp-client-socket>, buf :: <socket-buffer>, nbytes :: <integer>) => ()
  while (receive-all(peer, buf, 1))
    let data = buf.buffer-data;
    for (remaining from nbytes above 0 by -data.size)
      send-bytes(peer, data, end: min(remaining, data.size));
    end;
  end;
end function;

// Call `fn` with a stream, made by calling `make-stream` with a port number, while `serve`
// runs in another thread with the other end of the connection.
define function call-with-stream-and-peer
    (fn :: <function>, make-stream :: <function>, serve :: <function>,
     nbytes :: <integer>)
 => ()
  let peer-error = #f;
  with-socket (server = make(<tcp-server-socket>, address: "127.0.0.1", port: 0))
    local
      method run-peer ()
        block ()
          // The timeout is in case make-stream fails.
          with-socket (peer = accept(server, timeout: 10))
            socket-option(peer, $tcp-nodelay) := 1;
            let data = make(<byte-vector>, size: $peer-buffer-size,
                            fill: as(<integer>, '.'));
            serve(peer, make(<socket-buffer>, data: data), nbytes);
          end;
        exception (err :: <error>)
          peer-error := err;
        end;
      end method;
    let thread = make(<thread>, function: run-peer, name: "benchmark peer");
    block ()
      with-socket (stream = make-stream(server.socket-port))
        fn(stream);
      end;
    cleanup
      join-thread(thread);
    end;
  end;
  if (peer-error)
    error("the benchmark's peer thread failed: %s", peer-error);
  end;
end function;

// --------------------------------------------------------------------------------
// The streams being compared

// Make a stream using the network library. `bufsiz` is #f for the default size.
define function make-network-stream
    (port :: <integer>, bufsiz :: false-or(<integer>)) => (stream :: <stream>)
  make(net/<tcp-socket>, host: "127.0.0.1", port: port, no-delay?: #t,
       buffer-size: bufsiz)
end function;

// Make a <socket-stream>. `bufsiz` is #f for the default size.
define function make-socket-stream
    (port :: <integer>, bufsiz :: false-or(<integer>)) => (stream :: <stream>)
  if (bufsiz)
    // Data is received into the socket's own buffer and then copied to the stream's, so
    // both have to be the requested size.
    let data = make(<byte-vector>, size: bufsiz, fill: 0);
    let sock = make(<tcp-client-socket>, address: "127.0.0.1", port: port,
                    input-buffer: make(<socket-buffer>, data: data));
    make(<socket-stream>, socket: sock, buffer-size: bufsiz)
  else
    make(<socket-stream>,
         socket: make(<tcp-client-socket>, address: "127.0.0.1", port: port))
  end
end function;

// --------------------------------------------------------------------------------
// Benchmarks

define function benchmark-write
    (make-stream :: <function>, #key same-buffers? :: <boolean>) => ()
  let nbytes = bytes-per-iteration(*runner*);
  let chunk-size = integer-option(*runner*, "chunk-size");
  let bufsiz = same-buffers? & integer-option(*runner*, "buffer-size");
  let chunk = make(<byte-string>, size: chunk-size, fill: '.');
  call-with-stream-and-peer
    (method (stream :: <stream>)
       benchmark-repeat (iterations: integer-option(*runner*, "iterations"))
         for (remaining :: <integer> from nbytes above 0 by -chunk-size)
           write(stream, chunk, end: min(remaining, chunk-size));
         end;
         force-output(stream);
         // Wait until the peer has received everything.
         read-element(stream);
       end;
     end,
     rcurry(make-stream, bufsiz), serve-writer, nbytes);
end function;

define function benchmark-read
    (make-stream :: <function>, #key same-buffers? :: <boolean>) => ()
  let nbytes = bytes-per-iteration(*runner*);
  let chunk-size = integer-option(*runner*, "chunk-size");
  let bufsiz = same-buffers? & integer-option(*runner*, "buffer-size");
  let chunk = make(<byte-string>, size: chunk-size, fill: ' ');
  call-with-stream-and-peer
    (method (stream :: <stream>)
       benchmark-repeat (iterations: integer-option(*runner*, "iterations"))
         write-element(stream, '?');
         force-output(stream);
         // This signals an error if the connection is closed early.
         for (remaining :: <integer> from nbytes above 0 by -chunk-size)
           read-into!(stream, min(remaining, chunk-size), chunk);
         end;
       end;
     end,
     rcurry(make-stream, bufsiz), serve-reader, nbytes);
end function;

define benchmark write-network-default-buffers ()
  benchmark-write(make-network-stream);
end benchmark;

define benchmark write-sockets-default-buffers ()
  benchmark-write(make-socket-stream);
end benchmark;

define benchmark write-network-same-buffers ()
  benchmark-write(make-network-stream, same-buffers?: #t);
end benchmark;

define benchmark write-sockets-same-buffers ()
  benchmark-write(make-socket-stream, same-buffers?: #t);
end benchmark;

define benchmark read-network-default-buffers ()
  benchmark-read(make-network-stream);
end benchmark;

define benchmark read-sockets-default-buffers ()
  benchmark-read(make-socket-stream);
end benchmark;

define benchmark read-network-same-buffers ()
  benchmark-read(make-network-stream, same-buffers?: #t);
end benchmark;

define benchmark read-sockets-same-buffers ()
  benchmark-read(make-socket-stream, same-buffers?: #t);
end benchmark;

define suite stream-benchmark-suite ()
  benchmark write-network-default-buffers;
  benchmark write-sockets-default-buffers;
  benchmark write-network-same-buffers;
  benchmark write-sockets-same-buffers;
  benchmark read-network-default-buffers;
  benchmark read-sockets-default-buffers;
  benchmark read-network-same-buffers;
  benchmark read-sockets-same-buffers;
end suite;

// --------------------------------------------------------------------------------
// Comparison

// Description, network library benchmark, <socket-stream> benchmark
define constant $comparisons
  = #[#["write, default buffers",
        "write-network-default-buffers", "write-sockets-default-buffers"],
      #["write, same size buffers",
        "write-network-same-buffers", "write-sockets-same-buffers"],
      #["read, default buffers",
        "read-network-default-buffers", "read-sockets-default-buffers"],
      #["read, same size buffers",
        "read-network-same-buffers", "read-sockets-same-buffers"]];

// Return the median throughput, in megabytes per second, of the iterations of the named
// benchmark, or #f if it wasn't run or didn't finish.
define function median-throughput
    (result, name :: <string>, megabytes :: <integer>, iterations :: <integer>)
 => (mb/s :: false-or(<float>))
  let times = make(<stretchy-vector>);
  do-results(method (r)
               add!(times, r.result-seconds + r.result-microseconds / 1.0d6);
             end,
             result,
             test: method (r)
                     instance?(r, <benchmark-iteration-result>) & r.result-name = name
                   end);
  if (times.size == iterations)
    let times = sort(times);
    let mid = floor/(times.size, 2);
    let median = if (odd?(times.size))
                   times[mid]
                 else
                   (times[mid - 1] + times[mid]) / 2.0d0
                 end;
    megabytes / median
  end
end function;

define function print-comparison (runner :: <test-runner>, result) => ()
  let megabytes = integer-option(runner, "megabytes");
  let iterations = integer-option(runner, "iterations");
  format-out("\nMedian throughput in MB/s, %d iterations of %d MB, %d byte chunks,"
               " same size buffers are %d bytes\n\n",
             iterations, megabytes,
             integer-option(runner, "chunk-size"),
             integer-option(runner, "buffer-size"));
  format-out("%-26s %10s %15s %16s\n",
             "", "network", "<socket-stream>", "sockets/network");
  for (comparison in $comparisons)
    let (description, network-name, sockets-name) = apply(values, comparison);
    let network = median-throughput(result, network-name, megabytes, iterations);
    let sockets = median-throughput(result, sockets-name, megabytes, iterations);
    if (network | sockets)
      format-out("%-26s %10s %15s %16s\n",
                 description,
                 if (network) integer-to-string(round(network)) else "-" end,
                 if (sockets) integer-to-string(round(sockets)) else "-" end,
                 if (network & sockets)
                   let hundredths = round(100 * sockets / network);
                   let (whole, fraction) = floor/(hundredths, 100);
                   concatenate(integer-to-string(whole), ".",
                               integer-to-string(fraction, size: 2))
                 else
                   "-"
                 end);
    end;
  end;
  force-out();
end function;

define function main () => (status :: <integer>)
  block ()
    net/start-sockets();
    let parser = parse-args(application-arguments());
    if (get-option-value(parser, "list") | get-option-value(parser, "report-file"))
      // Let testworks do everything, without the comparison. This doesn't return.
      run-test-application(stream-benchmark-suite);
    end;
    let (runner, print-report)
      = make-runner-from-command-line(stream-benchmark-suite, parser);
    // Check the options now rather than have every benchmark fail.
    do(curry(integer-option, runner), key-sequence($default-options));
    let result = run-tests(runner, stream-benchmark-suite);
    print-report(result, *standard-output*);
    print-comparison(runner, result);
    if (result.result-status == $passed) 0 else 1 end
  exception (err :: <abort-command-error>)
    format-err("%s\n", err);
    force-err();
    err.exit-status
  end
end function;

exit-application(main());
