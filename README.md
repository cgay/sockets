# sockets

A sockets library for [Open Dylan](https://opendylan.org): TCP, UDP, and Unix domain
sockets, over IPv4 and IPv6, with timeouts and support for Dylan streams.

```dylan
with-socket (sock = make(<tcp-client-socket>, address: "example.com", port: 80))
  send-bytes(sock, "GET / HTTP/1.0\r\n\r\n");
  receive-line(sock)
end
```

The library exports two modules:

* `sockets` is the high-level API. See [doc/source/index.rst](doc/source/index.rst).
* `posix-sockets` is a thin layer over the C functions. See
  [doc/source/posix-sockets.rst](doc/source/posix-sockets.rst).

There are example
clients and servers in [examples/echo](examples/echo).

## Platforms

The library is tested on Linux and macOS. There is code for FreeBSD, but it has never been
built or tested there. Windows is not supported.

## Building and testing

Open Dylan 2026.2 or later is required. Run these commands in the top-level directory. The first installs the libraries that this
one depends on.

```shell
deft update
deft build sockets
```

The test suite is a shared library, which is run by `testworks-run`. (`deft test` doesn't
run it.) One test needs Internet access, to look up a host name.

```shell
deft build testworks-run sockets-test-suite
_build/bin/testworks-run --load libsockets-test-suite.so
```

On macOS the file is `libsockets-test-suite.dylib`.

To compare the speed of this library with that of Open Dylan's `network` library:

```shell
deft build stream-benchmark
_build/bin/stream-benchmark
```

## License

MIT. See [LICENSE.txt](LICENSE.txt).
