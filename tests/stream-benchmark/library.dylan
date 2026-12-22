Module: dylan-user

// Compares the throughput of <socket-stream> with that of Open Dylan's network library,
// in which the socket is itself a stream.

define library stream-benchmark
  use command-line-parser;
  use common-dylan;
  use io;
  use network,
    rename: { sockets => net/sockets };
  use sockets;
  use testworks;
  use uncommon-dylan;
end library;

define module stream-benchmark
  use byte-vector;
  use command-line-parser,
    import: { <abort-command-error>, exit-status, get-option-value, usage-error };
  use common-dylan;
  use format-out;
  use net/sockets,
    prefix: "net/";
  use sockets;
  use standard-io;
  use streams;
  use testworks;
  // For access to the benchmark results, from which the comparison is made.
  use %testworks,
    import: { <benchmark-iteration-result>,
              do-results,
              make-runner-from-command-line,
              parse-args,
              result-microseconds,
              result-name,
              result-seconds,
              result-status,
              $passed };
  use threads;
  use uncommon-utils;
end module;
