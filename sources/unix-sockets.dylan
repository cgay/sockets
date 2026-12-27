Module: sockets-impl


// Socket code that applies to all Unix flavors.  This code provides a Unix-specific
// interface that is slightly higher-level than the C-FFI API in two main ways:
//
// (1) It signals errors instead of returning -1 or other integer error value.
// (2) It accepts and returns <socket-address> objects instead of requiring the use of
//     <sockaddr*> et al.


// These values are the same on Linux, Darwin, and FreeBSD.
define enum errors ()
  $eintr  = 4 "EINTR";
  $einval = 22 "EINVAL";
  $erange = 34 "ERANGE";
end enum;

define function last-error
    (#key errno :: <integer> = c-errno())
 => (errno :: <integer>, message :: false-or(<string>))
  if (errno == 0)
    errno
  else
    let buflen = 1000;
    let buffer = make(<byte-string>, size: buflen);
    let res = c-strerror-r(errno, buffer, buflen);
    let epos = position(buffer, '\0') | buflen;
    if (res == 0)
      values(errno, copy-sequence(buffer, end: epos))
    elseif (res == $erange)
      // ERANGE means the message is truncated, which we can live with.
      values(errno, concatenate(copy-sequence(buffer, end: epos), " [truncated]"))
    else
      values(errno, format-to-string("bug: couldn't get error message; strerror_r returned %d",
                                     res))
    end
  end
end function;

// Choose the error class to signal for a given errno value.
define function errno-error-class
    (errno :: <integer>) => (class :: subclass(<socket-error>))
  select (errno)
    $eaddrinuse           => <address-in-use-error>;
    $econnrefused         => <connection-refused-error>;
    $econnreset, $epipe   => <connection-reset-error>;
    $etimedout, $eagain   => <socket-timeout-error>;
    otherwise             => <socket-error>;
  end
end function;

// Signal an error for the current errno value, or for `errno` if supplied. If class is
// not supplied it is chosen based on errno.
define function unix-socket-error
    (syscall-name :: <string>,
     #key class :: false-or(subclass(<socket-error>)),
          errno :: <integer> = c-errno())
  let (errno, message) = last-error(errno: errno);
  error(make(class | errno-error-class(errno),
             errno: errno,
             format-string: concatenate(syscall-name, ": %s (error %d)"),
             format-arguments: list(message, errno)));
end function;

// A pattern that comes up frequently. This is sometimes used when it isn't necessary to
// handle EINTR, but the handling should be harmless.
define macro with-unix-socket-error
    { with-unix-socket-error (?syscall-name:expression) ?:body end }
 => { c-clear-errno();
      let result = with-interrupt-repeat ?body end;
      if (-1 == result)
        unix-socket-error(?syscall-name);
      else
        result
      end
    }
end macro;

define macro with-interrupt-repeat
    { with-interrupt-repeat ?:body end }
 => { iterate loop()
        c-clear-errno();
        let result = ?body;
        if(result < 0 & c-errno() == $EINTR)
          loop()
        else
          result
        end if;
      end iterate
    }
end macro;

// --------------------------------------------------------------------------------
// Waiting and timeouts
//
// Timeouts are implemented with poll rather than with the SO_RCVTIMEO and SO_SNDTIMEO
// socket options because those don't apply to connect on all platforms, and because
// poll lets a timeout be a deadline for a whole operation, such as sending a large
// buffer, rather than a limit on each system call.
//
// The descriptors of <socket> objects are always in non-blocking mode so that a system
// call never blocks after poll has said the descriptor is ready. (That can happen, for
// example, when two threads accept on the same server socket, or when Linux discards a
// UDP datagram with a bad checksum.) A blocking wait is a poll with no timeout.

// Return the number of milliseconds since an arbitrary fixed point, unaffected by changes to
// the system clock.
define function monotonic-milliseconds () => (milliseconds :: <integer>)
  floor/(monotonic-nanoseconds(), 1000000)
end function;

// Return the time, in milliseconds on the monotonic clock, when a timeout of `timeout`
// seconds that starts now expires, or #f if there is no timeout.
define function timeout-deadline (timeout :: <timeout>) => (deadline :: false-or(<integer>))
  check-timeout(timeout);
  if (timeout)
    monotonic-milliseconds() + ceiling(timeout * 1000)
  end
end function;

// The largest timeout poll accepts (INT_MAX milliseconds, about 24 days).
define constant $max-poll-milliseconds = 2147483647;

// Return the poll timeout for `deadline`: -1 (wait forever) if there is no deadline,
// otherwise the number of milliseconds remaining, which is 0 if the deadline has passed.
define function deadline-milliseconds
    (deadline :: false-or(<integer>)) => (milliseconds :: <integer>)
  if (deadline)
    min(max(0, deadline - monotonic-milliseconds()), $max-poll-milliseconds)
  else
    -1
  end
end function;

// Return the timeout, in seconds, that remains until `deadline`, for passing to a
// function that takes a `timeout:` argument. Returns 0 if the deadline has passed (so
// that data that is already available can still be received) or `timeout` (normally #f)
// if there is no deadline.
define function deadline-timeout
    (deadline :: false-or(<integer>), timeout :: <timeout>) => (timeout :: <timeout>)
  if (deadline)
    deadline-milliseconds(deadline) / 1000.0d0
  else
    timeout
  end
end function;

// Wait until `fd` is ready for one of `events` (a logior of $pollin and $pollout) or
// until `deadline` passes. Returns the poll revents bits, which are 0 if the deadline
// passed. $pollerr and $pollhup may be set even if they weren't requested; they mean
// that the next operation on the descriptor will report an error or end of input
// without blocking.
define function poll-descriptor
    (fd :: <integer>, events :: <integer>, deadline :: false-or(<integer>))
 => (revents :: <integer>)
  with-stack-structure (pfd :: <pollfd*>)
    iterate loop ()
      pfd.pollfd-fd := fd;
      pfd.pollfd-events := events;
      pfd.pollfd-revents := 0;
      c-clear-errno();
      let count = c-poll(pfd, 1, deadline-milliseconds(deadline));
      case
        count > 0 =>
          let revents = logand(pfd.pollfd-revents, #xffff);
          if (logand(revents, $pollnval) ~= 0)
            socket-error("poll: descriptor %d is not open", fd);
          end;
          revents;
        count == 0 =>
          0;
        c-errno() == $eintr =>
          loop();
        otherwise =>
          unix-socket-error("poll");
      end case
    end iterate
  end
end function;

define function socket-timeout-error
    (operation :: <string>, timeout :: <timeout>)
  error(make(<socket-timeout-error>,
             format-string: "%s timed out after %s seconds",
             format-arguments: list(operation, timeout)))
end function;

// Call `syscall`, a function that calls a socket system call that would block until
// `fd` is ready for `events`, and return its result. If the call fails because it would
// block, wait for the descriptor to become ready and call it again. If `deadline` is
// supplied, signal <socket-timeout-error> if the descriptor isn't ready in time.
// `syscall` must return a negative value and set errno when it fails. Any other failure
// is signalled as a <socket-error>. EINTR is handled by retrying.
//
// Use `poll?: #f` if poll may report that the descriptor is ready when the call would
// still block. Then the call is simply retried at short intervals.
//
// When there is a deadline, poll is called before the system call, as well as when it
// would block, so that the deadline is honored even if the descriptor is in blocking
// mode. (Descriptors of <socket> objects never are, but a descriptor passed to the
// low-level functions might be.)
define function call-when-ready
    (syscall-name :: <string>, fd :: <integer>, events :: <integer>,
     deadline :: false-or(<integer>), timeout :: <timeout>, syscall :: <function>,
     #key poll? :: <boolean> = #t)
 => (result :: <integer>)
  local method wait ()
          if (poll-descriptor(fd, events, deadline) == 0)
            socket-timeout-error(syscall-name, timeout);
          end;
        end method;
  if (deadline)
    wait();
  end;
  // `ready?` is true if poll has just said that the descriptor is ready.
  iterate loop (ready? :: <boolean> = (deadline ~== #f))
    c-clear-errno();
    let result :: <integer> = syscall();
    if (result >= 0)
      result
    else
      let errno = c-errno();
      case
        errno == $eintr =>
          loop(ready?);
        // EWOULDBLOCK is the same as EAGAIN on all supported platforms.
        errno == $eagain & (deadline | descriptor-nonblocking?(fd)) =>
          // When Linux is short of memory for sockets, poll says that a socket is ready for
          // output but send fails. Without a pause this would be a busy loop, which takes time
          // from whatever has to receive data so that memory is freed.
          if (poll? & ~(ready? & events == $pollout))
            wait();
            loop(#t);
          else
            pause-before-retry(syscall-name, deadline, timeout);
            loop(#f);
          end;
        // This is how macOS says that the receiver's queue is full, even if the
        // descriptor is in blocking mode.
        errno == $enobufs & events == $pollout & unix-datagram-descriptor?(fd) =>
          pause-before-retry(syscall-name, deadline, timeout);
          loop(#f);
        otherwise =>
          // Note that a blocking descriptor fails with EAGAIN when a timeout set with
          // the SO_RCVTIMEO or SO_SNDTIMEO option expires, which is signalled as a
          // <socket-timeout-error>.
          unix-socket-error(syscall-name, errno: errno);
      end case
    end if
  end iterate
end function;

// Return true if `fd` is a unix domain datagram socket.
define function unix-datagram-descriptor?
    (fd :: <integer>) => (unix-datagram? :: <boolean>)
  socket-option(fd, $so-type) == $sock-dgram
    & instance?(host-and-port(fd), <unix-address>)
end function;

// Wait a short time before retrying a system call that would block, for the cases
// in which poll can't tell when it would succeed. Signals <socket-timeout-error> if
// `deadline` has passed.
define function pause-before-retry
    (operation :: <string>, deadline :: false-or(<integer>), timeout :: <timeout>) => ()
  if (deadline & deadline-milliseconds(deadline) == 0)
    socket-timeout-error(operation, timeout);
  end;
  let resume = monotonic-milliseconds() + $retry-milliseconds;
  // poll ignores a descriptor of -1, so this just waits.
  poll-descriptor(-1, 0, iff(deadline, min(deadline, resume), resume));
end function;

define constant $retry-milliseconds = 10;

// Return true if `fd` is in non-blocking mode.
define function descriptor-nonblocking?
    (fd :: <integer>) => (nonblocking? :: <boolean>)
  let status = with-unix-socket-error ("fcntl")
                 c-get-nonblocking(fd)
               end;
  status == 1
end function;

// Put `fd` in non-blocking mode if `nonblocking?` is true, otherwise in blocking mode.
define function descriptor-nonblocking?-setter
    (nonblocking? :: <boolean>, fd :: <integer>) => (nonblocking? :: <boolean>)
  with-unix-socket-error ("fcntl")
    c-set-nonblocking(fd, iff(nonblocking?, 1, 0))
  end;
  nonblocking?
end function;

define method wait-for-socket
    (sock :: <socket>, #key input? :: <boolean> = #t, output? :: <boolean>,
                            timeout :: <timeout>)
 => (input-ready? :: <boolean>, output-ready? :: <boolean>)
  if (input? & sock.socket-input-buffer.unconsumed-bytes > 0)
    // Data that has already been received can be read without waiting. Check whether
    // output is possible too, but don't wait for it.
    let output-ready?
      = if (output?)
          let (_, ready?) = wait-for-socket(socket-descriptor(sock),
                                            input?: #f, output?: #t, timeout: 0);
          ready?
        end;
    values(#t, output-ready?)
  else
    wait-for-socket(socket-descriptor(sock),
                    input?: input?, output?: output?, timeout: timeout)
  end
end method;

define method wait-for-socket
    (fd :: <uint>, #key input? :: <boolean> = #t, output? :: <boolean>,
                        timeout :: <timeout>)
 => (input-ready? :: <boolean>, output-ready? :: <boolean>)
  if (~input? & ~output?)
    socket-error("wait-for-socket: at least one of input? and output? must be true");
  end;
  let events = logior(iff(input?, $pollin, 0), iff(output?, $pollout, 0));
  let revents = poll-descriptor(fd, events, timeout-deadline(timeout));
  // An error or hangup means the next operation won't block, so report the descriptor
  // ready for whatever was asked.
  let error? = logand(revents, logior($pollerr, $pollhup)) ~= 0;
  values(input? & (error? | logand(revents, $pollin) ~= 0),
         output? & (error? | logand(revents, $pollout) ~= 0))
end method;

define method shutdown
    (sock :: <socket>, direction :: <shutdown-direction>) => ()
  shutdown(socket-descriptor(sock), direction)
end method;

define method shutdown
    (fd :: <uint>, direction :: <shutdown-direction>) => ()
  let how = select (direction)
              #"input" => $shut-rd;
              #"output" => $shut-wr;
              #"both" => $shut-rdwr;
            end;
  with-unix-socket-error ("shutdown")
    let status = c-shutdown(fd, how);
    if (status < 0 & direction == #"both" & c-errno() == $enotconn)
      // If input is already shut down, which includes when the peer has sent end of input,
      // macOS fails without shutting down output. If the socket really isn't connected
      // this fails too.
      c-shutdown(fd, $shut-wr)
    else
      status
    end
  end;
end method;

// Execute body; if it exits non-locally, close sock so that its descriptor isn't leaked.
// For use in socket `initialize` methods: if initialization fails the caller never gets
// the socket, so has no way to close it.
define macro closing-socket-on-failure
  { closing-socket-on-failure (?sock:expression) ?:body end }
    => { let done? = #f;
         block ()
           ?body;
           done? := #t;
         cleanup
           if (~done?)
             close-quietly(?sock);
           end;
         end }
end macro;

define macro with-sockaddr
    { with-sockaddr (?sockaddr-var:name, ?pointer-type-var:name = ?addr:expression, ?port:expression)
        ?:body
      end }
 => { with-stack-structure (_storage :: <sockaddr-storage*>)
        clear-memory!(_storage, size-of(<sockaddr-storage>));
        let _addr :: <socket-address> = concrete-address(?addr);
        initialize-sockaddr-storage(_storage, _addr, ?port);
        let ?pointer-type-var = socket-address-info(_addr);
        let ?sockaddr-var = pointer-cast(?pointer-type-var, _storage);
        ?body
      end }
end macro;

define method socket-address-info (addr :: <ipv4-address>)
  values(<sockaddr-in*>, $af-inet, sin-addr*, sin-port, sin-port-setter)
end method;

define method socket-address-info (addr :: <ipv6-address>)
  values(<sockaddr-in6*>, $af-inet6, sin6-addr*, sin6-port, sin6-port-setter)
end method;

define method socket-address-info (host :: <host>)
  socket-address-info(concrete-address(host))
end method;

define method socket-address-info (addr :: <unix-address>)
  values(<sockaddr-un*>, $af-unix, #f, #f, #f)
end method;

// Return the length of the C sockaddr struct for `addr`, for passing to a system call.
define function socket-address-length (addr :: <socket-address>) => (length :: <integer>)
  let addr = concrete-address(addr);
  if (instance?(addr, <unix-address>) & addr.abstract-address?)
    // The length says where an abstract address ends, since it may contain NULs.
    $sun-path-offset + addr.address-string.size
  else
    size-of(referenced-type(socket-address-info(addr)))
  end
end function;

define function address-family (addr :: <socket-address>) => (family :: <uint>)
  let (_, family) = socket-address-info(addr);
  family
end function;

define method platform-socket-class (class == <tcp-client-socket>) => (class :: <class>)
  <unix-tcp-client-socket>
end method;

define method platform-socket-class (class == <tcp-server-socket>) => (class :: <class>)
  <unix-tcp-server-socket>
end method;

define method platform-socket-class (class == <udp-client-socket>) => (class :: <class>)
  <unix-udp-client-socket>
end method;

define method platform-socket-class (class == <udp-server-socket>) => (class :: <class>)
  <unix-udp-server-socket>
end method;

define class <unix-tcp-server-socket> (<tcp-server-socket>) end;

define method initialize
    (sock :: <unix-tcp-server-socket>, #key backlog :: <uint> = $somaxconn)
 => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    unless (sock.%descriptor)
      sock.%descriptor
        := socket(sock.socket-address.address-family, $sock-stream, $af-unspec);
    end;
    descriptor-nonblocking?(sock.%descriptor) := #t;
    // This must be set before bind to have any effect. Without it a server can't be
    // restarted until the OS forgets its old connections, which may take minutes.
    socket-option(sock.%descriptor, $so-reuseaddr) := 1;
    bind(sock.%descriptor, sock.socket-address, sock.socket-port);
    // Must call next-method after bind so that a port is assigned to the socket descriptor
    // before initialize(<ip-socket-mixin>) tries to read it and store it in socket-port.
    next-method();
    listen(sock.%descriptor, backlog: backlog);
  end;
end method;

define class <unix-tcp-client-socket> (<tcp-client-socket>) end;

define method initialize
    (sock :: <unix-tcp-client-socket>, #key descriptor)
 => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    if (descriptor)
      // A descriptor provided by `accept`, for example, is already connected.
      descriptor-nonblocking?(descriptor) := #t;
    else
      open-and-connect(sock, $sock-stream);
    end;
    next-method();
  end;
end method;

// Create sock's descriptor and connect it to sock's address. If the address is a <host>
// try each of its addresses in turn until one works. If none does, the error for the last
// one is signalled.
//
// The socket's timeout applies to the whole operation. So that an address that doesn't
// respond can't use up all the time, each address gets an equal share of what remains.
define function open-and-connect
    (sock :: <ip-socket-mixin>, socket-type :: <integer>) => ()
  let timeout = sock.socket-timeout;
  let deadline = timeout-deadline(timeout);
  local method try (addr :: <socket-address>, timeout :: <timeout>) => ()
          // Each attempt needs a new descriptor. The addresses may be of different
          // families, and the state of a socket that failed to connect is unspecified.
          sock.%descriptor := socket(addr.address-family, socket-type, $af-unspec);
          descriptor-nonblocking?(sock.%descriptor) := #t;
          connect(sock.%descriptor, addr, sock.socket-port, timeout: timeout);
        end method;
  let addresses = as(<list>, sock.socket-address.concrete-addresses);
  iterate loop (addrs :: <list> = addresses)
    let remaining = addrs.size;
    // If there's only one address use the original timeout, so that it's what the error
    // message says.
    let timeout = iff(deadline & addresses.size > 1,
                      deadline-timeout(deadline, timeout) / remaining,
                      timeout);
    let connected?
      = block ()
          try(addrs.head, timeout);
          #t
        exception (<socket-error>, test: method (err) remaining > 1 end)
          close-quietly(sock);
          #f
        end;
    if (~connected?)
      loop(addrs.tail);
    end;
  end iterate;
end function;

define class <unix-udp-server-socket> (<udp-server-socket>) end;

define method initialize
    (sock :: <unix-udp-server-socket>, #key) => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    unless (sock.%descriptor)
      sock.%descriptor
        := socket(sock.socket-address.address-family, $sock-dgram, $af-unspec);
    end;
    descriptor-nonblocking?(sock.%descriptor) := #t;
    bind(sock.%descriptor, sock.socket-address, sock.socket-port);
    // Call next-method after bind so that a port is assigned to the socket descriptor
    // before initialize(<ip-socket-mixin>) tries to update sock.socket-port.
    next-method();
  end;
end method;

define class <unix-udp-client-socket> (<udp-client-socket>) end;

define method initialize
    (sock :: <unix-udp-client-socket>, #key descriptor)
 => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    next-method();
    // Connecting a UDP socket only records the peer address, so it doesn't wait. It can
    // still fail, for example if this machine has no route to an IPv6 address.
    if (descriptor)
      descriptor-nonblocking?(descriptor) := #t;
      connect(descriptor, sock.socket-address, sock.socket-port);
    else
      open-and-connect(sock, $sock-dgram);
    end;
  end;
end method;

define constant $inet-addrstrlen :: <integer> = 16; // includes '\0'

// e.g., ffff:ffff:ffff:ffff:ffff:ffff:255.255.255.255 plus '\0'
define constant $inet6-addrstrlen :: <integer> = 46;

define function listen
    (sock-fd :: <integer>, #key backlog :: <integer> = $somaxconn) => ()
  with-unix-socket-error ("listen")
    c-listen(sock-fd, backlog);
  end;
end function;

define function socket
    (address-family :: <integer>, socket-type :: <integer>, protocol :: <integer>)
 => (sock-fd :: <integer>)
  with-unix-socket-error ("socket")
    c-socket(address-family, socket-type, protocol)
  end
end function;

// addr is a sin.sin_addr or sin6.sin6_addr
define function inet-ntop
    (address-family :: <integer>, addr :: <c-char*>) => (addr :: <string>)
  let length = select (address-family)
                 $af-inet => $inet-addrstrlen;
                 $af-inet6 => $inet6-addrstrlen
               end;
  let buffer = make(<byte-vector>, size: length, fill: 0);
  with-c-string (presentation-address = buffer)
    c-inet-ntop(address-family, addr, presentation-address, length);
    as(<byte-string>, presentation-address) // makes a copy
  end
end function;

define function inet-pton (src :: <ip-address>, dst :: <c-char*>) => ()
  c-clear-errno();
  let status
    = with-c-string (buffer = src.address-string)
        c-inet-pton(src.address-family, buffer, dst);
      end;
  select (status)
    1 => #f;                    // success, oddly enough
    0 =>
      error(make(<invalid-ip-address>,
                 format-string: "inet_pton could not parse %= as an IPv4 or IPv6 address",
                 format-arguments: list(src.address-string)));
    otherwise =>
      unix-socket-error("inet_pton", class: <invalid-ip-address>);
  end;
end function;

define method address-bytes
    (addr :: <ip-address>) => (bytes :: false-or(<byte-vector>))
  block ()
    with-stack-structure (storage :: <sockaddr-storage*>) // more than large enough
      let ptr = pointer-cast(<c-char*>, storage);
      inet-pton(addr, ptr);
      let bytes = make(<byte-vector>, size: iff(instance?(addr, <ipv4-address>), 4, 16));
      for (i from 0 below bytes.size)
        // Mask because C chars may be signed.
        bytes[i] := logand(as(<integer>, pointer-value(ptr, index: i)), #xff);
      end;
      bytes
    end
  exception (<invalid-ip-address>)
    #f
  end
end method;

// Return the scope id, for a sockaddr_in6, that corresponds to an IPv6 address's zone.
define function zone-scope-id (zone :: false-or(<string>)) => (scope-id :: <uint>)
  if (~zone)
    0
  else
    let index = with-c-string (name = zone)
                  c-if-nametoindex(name)
                end;
    if (index > 0)
      index
    elseif (~zone.empty? & zone.size < 10 & every?(decimal-digit?, zone))
      string-to-integer(zone)
    else
      socket-error("there is no network interface named %=", zone);
    end
  end
end function;

// Return the zone that corresponds to the scope id in a sockaddr_in6: the name of the
// interface, or its number if it has no name. 0 means there is no zone.
define function scope-id-zone (scope-id :: <uint>) => (zone :: false-or(<string>))
  if (scope-id > 0)
    with-c-string (name = make(<byte-string>, size: $if-namesize, fill: '\0'))
      if (null-pointer?(c-if-indextoname(scope-id, name)))
        integer-to-string(scope-id)
      else
        as(<byte-string>, name) // makes a copy
      end
    end
  end
end function;

define function make-ipv6-address
    (sin6 :: <sockaddr-in6*>) => (addr :: <ipv6-address>)
  make(<ipv6-address>,
       string: inet-ntop($af-inet6, pointer-cast(<c-char*>, sin6.sin6-addr*)),
       zone: scope-id-zone(sin6.sin6-scope-id))
end function;

define function bind
    (sock-fd :: <integer>, addr :: <socket-address>, port :: <port?>) => ()
  with-sockaddr (sockaddr, ptr-type = addr, port)
    with-unix-socket-error ("bind")
      c-bind(sock-fd, sockaddr, socket-address-length(addr))
    end
  end;
end function;

// Accept a connection on server socket `sock-fd`, waiting for one if necessary. If
// `timeout` is not #f and no connection arrives within `timeout` seconds, signal
// <socket-timeout-error>.
define function posix-accept
    (sock-fd :: <integer>, #key timeout :: <timeout>)
 => (peer-fd :: <integer>, peer-addr :: <socket-address>, peer-port :: <port>)
  let deadline = timeout-deadline(timeout);
  with-stack-structure (storage :: <sockaddr-storage*>)
    clear-memory!(storage, size-of(<sockaddr-storage>));
    with-stack-structure (storage-size :: <c-int*>)
      pointer-value(storage-size) := size-of(<sockaddr-storage>);
      let peer-fd
        = call-when-ready("accept", sock-fd, $pollin, deadline, timeout,
                          method ()
                            pointer-value(storage-size) := size-of(<sockaddr-storage>);
                            c-accept(sock-fd, storage, storage-size)
                          end);
      let (peer-addr, peer-port)
        = sockaddr-address-and-port(storage, pointer-value(storage-size));
      values(peer-fd, peer-addr, peer-port)
    end
  end
end function;

// Return the address and port in a sockaddr that was filled in by the OS, which said that
// it is `length` bytes long. The port is 0 for unix domain sockets.
define function sockaddr-address-and-port
    (storage :: <sockaddr-storage*>, length :: <integer>)
 => (addr :: <socket-address>, port :: <port>)
  select (storage.ss-family)
    $af-inet =>
      let sin = pointer-cast(<sockaddr-in*>, storage);
      values(make(<ipv4-address>,
                  string: inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*))),
             c-ntohs(sin.sin-port));
    $af-inet6 =>
      let sin6 = pointer-cast(<sockaddr-in6*>, storage);
      values(make-ipv6-address(sin6), c-ntohs(sin6.sin6-port));
    $af-unix =>
      values(make(<unix-address>,
                  string: sun-path(pointer-cast(<sockaddr-un*>, storage), length)),
             0);
    otherwise =>
      socket-error("unexpected address family (%d) in socket address", storage.ss-family);
  end
end function;

define method host-and-port
    (sock :: <socket>) => (addr :: <socket-address>, port :: <port?>)
  host-and-port(socket-descriptor(sock))
end method;

define method host-and-port
    (sock-fd :: <uint>) => (addr :: <socket-address>, port :: <port?>)
  with-stack-structure (storage :: <sockaddr-storage*>)
    clear-memory!(storage, size-of(<sockaddr-storage>));
    with-stack-structure (address-len :: <socklen-t*>)
      pointer-value(address-len) := size-of(<sockaddr-storage>);
      with-unix-socket-error ("getsockname")
        c-getsockname(sock-fd, storage, address-len);
      end;
      sockaddr-address-and-port(storage, pointer-value(address-len))
    end
  end
end method;

// This method has overrides for the datagram server sockets, which return the peer's
// address and port.
define method receive-bytes
    (sock :: <socket>,
     #key count :: <uint?>, buffer, timeout :: <timeout> = sock.socket-timeout,
          flags :: <uint> = 0)
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  if (buffer)
    socket-error("the buffer: argument to receive-bytes may only be used with a socket"
                   " descriptor; a <socket> always uses its own input buffer");
  end;
  receive-bytes(socket-descriptor(sock),
                count: count, buffer: sock.socket-input-buffer, timeout: timeout,
                flags: flags)
end method;

// Low-level version for socket descriptors, which have no buffer of their own, so the
// caller must pass one.
define method receive-bytes
    (sock-fd :: <uint>,
     #key count :: <uint?>, buffer :: false-or(<socket-buffer>), timeout :: <timeout>,
          flags :: <uint> = 0)
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  let buf :: <socket-buffer>
    = buffer | socket-error("receive-bytes requires a buffer: argument when called"
                              " with a socket descriptor");
  // Make room for all `count` bytes up front (or at least one byte) so that we don't
  // repeatedly slide or grow the buffer inside the loop.
  buffer-ensure-space(buf, count: count);
  let deadline = timeout-deadline(timeout);
  // Peeking again would only get the same data again, so don't try to get `count` bytes.
  let peek? = logand(flags, $msg-peek) ~= 0;
  iterate loop (got :: <uint> = 0)
    if (got > 0 & (~count | got >= count | peek?))
      values(got, #f, #f)
    else
      if (buf.buffer-full-at-end?)
        buffer-ensure-space(buf);
      end;
      local method call-recv ()
          // Re-read the buffer state each time because buffer-ensure-space may
          // have replaced the data vector or moved the data.
          let data :: <byte-vector> = buf.buffer-data;
          let epos :: <uint> = buf.buffer-epos;
          let available :: <uint> = data.size - epos;
          with-object-byte-storage (address = data)
            // Take care here not to request more than a TOTAL of `count` bytes,
            // if `count` was given, because (for example) if the MSG_WAITALL
            // socket option has been set and we request more than the user
            // requests we might block unexpectedly.
            let n = iff(count,
                        min(available, count - got),
                        available);
            c-recv(sock-fd, u%+(address, epos), n, flags)
          end
        end method;
      let n :: <integer>
        = if (logand(flags, $msg-oob) ~= 0)
            receive-urgent-when-ready("recv", sock-fd, deadline, timeout, call-recv)
          else
            call-when-ready("recv", sock-fd, $pollin, deadline, timeout, call-recv)
          end;
      if (n == 0)
        values(got, #f, #f)  // end of input (peer closed the connection)
      else
        buf.buffer-epos := buf.buffer-epos + n;
        loop(got + n)
      end
    end
  end
end method;

// Like call-when-ready, but for a `syscall` that receives urgent data, with $msg-oob. It
// retries at short intervals because on macOS poll doesn't report urgent data unless there is
// also other data to receive. Returns 0 at end of input.
define function receive-urgent-when-ready
    (syscall-name :: <string>, fd :: <integer>, deadline :: false-or(<integer>),
     timeout :: <timeout>, syscall :: <function>)
 => (result :: <integer>)
  iterate loop ()
    // Check this first, in case urgent data and then end of input arrive after the call.
    let end-of-input?
      = logand(poll-descriptor(fd, logior($pollin, $pollrdhup), monotonic-milliseconds()),
               logior($pollhup, $pollrdhup)) ~= 0;
    c-clear-errno();
    let result :: <integer> = syscall();
    let errno = c-errno();
    case
      result >= 0 =>
        result;
      errno == $eintr =>
        loop();
      // EINVAL means there is no urgent data, and EAGAIN that it was announced but hasn't
      // arrived. EINVAL also means that it is being received along with the other data.
      errno == $eagain
        | (errno == $einval & socket-option(fd, $so-oobinline) == 0) =>
        if (end-of-input?)
          0
        else
          pause-before-retry(syscall-name, deadline, timeout);
          loop()
        end;
      otherwise =>
        unix-socket-error(syscall-name, errno: errno);
    end case
  end iterate
end function;

// UDP server sockets call POSIX recvfrom and return the peer address+port.  Each call
// receives exactly one datagram, which is appended to the input buffer at buffer-epos.
// If the datagram is larger than the free space in the buffer the excess is discarded by
// the OS, so `count` may be used to request a minimum amount of free space.
define method receive-bytes
    (sock :: <udp-server-socket>,
     #key count :: <uint?>, buffer, timeout :: <timeout> = sock.socket-timeout,
          flags :: <uint> = 0)
 => (nbytes :: <uint>, peer-addr :: <socket-address>, peer-port :: <port>)
  receive-datagram(sock, count, buffer, timeout, flags)
end method;

define function receive-datagram
    (sock :: <server-socket>, count :: <uint?>, buffer, timeout :: <timeout>,
     flags :: <uint>)
 => (nbytes :: <uint>, peer-addr :: <socket-address>, peer-port :: <port>)
  if (buffer)
    socket-error("the buffer: argument to receive-bytes may only be used with a socket"
                   " descriptor; a <socket> always uses its own input buffer");
  end;
  let fd = socket-descriptor(sock);
  let buf :: <socket-buffer> = sock.socket-input-buffer;
  buffer-ensure-space(buf, count: count);
  let deadline = timeout-deadline(timeout);
  with-stack-structure (storage :: <sockaddr-storage*>)
    clear-memory!(storage, size-of(<sockaddr-storage>));
    with-stack-structure (sockaddr-len :: <socklen-t*>)
      pointer-value(sockaddr-len) := size-of(<sockaddr-storage>);
      let nbytes :: <integer>
        = call-when-ready
            ("recvfrom", fd, $pollin, deadline, timeout,
             method ()
               pointer-value(sockaddr-len) := size-of(<sockaddr-storage>);
               let data :: <byte-vector> = buf.buffer-data;
               let epos :: <uint> = buf.buffer-epos;
               let available :: <uint> = data.size - epos;
               with-object-byte-storage (address = data)
                 c-recvfrom(fd, u%+(address, epos), available, flags,
                            pointer-cast(<sockaddr*>, storage), sockaddr-len)
               end
             end);
      buf.buffer-epos := buf.buffer-epos + nbytes;
      let length = pointer-value(sockaddr-len);
      if (length == 0)
        // This is how recvfrom says that the sender, a unix domain socket, isn't bound to
        // an address.
        values(nbytes, make(<unix-address>, string: ""), 0)
      else
        let (peer-addr, peer-port) = sockaddr-address-and-port(storage, length);
        values(nbytes, peer-addr, peer-port)
      end
    end
  end
end function;

define method send-bytes
    (sock-fd :: <uint>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size,
          address :: <socket-address?>, port :: <port?>, timeout :: <timeout>,
          flags :: <uint> = 0)
 => ()
  let deadline = timeout-deadline(timeout);
  let sent :: <integer> = 0;
  // Record how much was sent in any error, so that the caller can send the rest.
  let handler <socket-error>
    = method (err :: <socket-error>, next-handler :: <function>)
        err.%bytes-sent := sent;
        next-handler()
      end;
  iterate loop ()
    let remaining = epos - start - sent;
    if (remaining > 0)
      let n = if (address)
                with-sockaddr (sockaddr, ptr-type = address, port)
                  let sockaddr-len = socket-address-length(address);
                  call-when-ready
                    ("sendto", sock-fd, $pollout, deadline, timeout,
                     method ()
                       with-object-byte-storage (address = bytes)
                         let offset-address = u%+(address, start + sent);
                         c-sendto(sock-fd, offset-address, remaining, flags,
                                  sockaddr, sockaddr-len)
                       end
                     end,
                     // For a unix domain socket poll doesn't take into account whether
                     // the receiver's queue is full.
                     poll?: address.address-family ~== $af-unix)
                end
              else
                call-when-ready
                  ("send", sock-fd, $pollout, deadline, timeout,
                   method ()
                     with-object-byte-storage (address = bytes)
                       let offset-address = u%+(address, start + sent);
                       c-send(sock-fd, offset-address, remaining, flags)
                     end
                   end)
              end;
      sent := sent + n;
      loop();
    end;
  end;
end method;

define not-inline function initialize-sockaddr-storage
    (storage :: <sockaddr-storage*>, addr :: <socket-address>, port :: <port?>) => ()
  let (ptr-type, family, addr*, _, port-setter)
    = socket-address-info(addr);
  set-sockaddr-length(storage, size-of(referenced-type(ptr-type)));
  storage.ss-family := family;
  let sockaddr = pointer-cast(ptr-type, storage);
  // Decide based on the address type, not on `port`, because callers commonly pass a
  // port of 0 for unix addresses (e.g. a defaulted command-line argument).
  if (port-setter)
    port-setter(c-htons(port | 0), sockaddr);
    inet-pton(addr, pointer-cast(<c-char*>, sockaddr.addr*));
    if (instance?(addr, <ipv6-address>))
      sin6-scope-id(sockaddr) := zone-scope-id(addr.address-zone);
    end;
  else
    sockaddr.sun-path := addr.address-string; // unix addresses have no port
  end;
end function;

// Connect `sock-fd` to `addr` and `port`. If `addr` is a <host> only its first address is
// tried, since a descriptor can't be used again after a failed attempt. If `timeout` is not #f and the connection
// isn't established within `timeout` seconds, signal <socket-timeout-error>. A blocking
// descriptor is temporarily put in non-blocking mode to implement the timeout.
define function connect
    (sock-fd :: <integer>, addr :: <socket-address>, port :: <port?>,
     #key timeout :: <timeout>)
 => ()
  let deadline = timeout-deadline(timeout);
  let restore-blocking? = deadline & ~descriptor-nonblocking?(sock-fd);
  if (restore-blocking?)
    descriptor-nonblocking?(sock-fd) := #t;
  end;
  block ()
    with-sockaddr (sockaddr, ptr-type = addr, port)
      iterate loop ()
        c-clear-errno();
        let status = c-connect(sock-fd, sockaddr, socket-address-length(addr));
        let errno = c-errno();
        case
          status >= 0 =>
            #f;                 // connected
          // EINPROGRESS means a non-blocking connect has started. EINTR means a blocking
          // connect was interrupted but continues in the background; calling connect
          // again would fail with EALREADY. Either way, wait for it to finish.
          errno == $einprogress | errno == $eintr =>
            if (poll-descriptor(sock-fd, $pollout, deadline) == 0)
              socket-timeout-error("connect", timeout);
            end;
            // The descriptor is writable when the connection succeeds or fails. SO_ERROR
            // says which.
            let connect-errno = socket-option(sock-fd, $so-error);
            if (connect-errno ~= 0)
              unix-socket-error("connect", errno: connect-errno);
            end;
          // On Linux this means that a unix domain server's listen queue is full, and the
          // connection has not been started. (macOS fails with ECONNREFUSED instead, which
          // can't be distinguished from there being no server.)
          errno == $eagain
            & addr.address-family == $af-unix
            & (deadline | descriptor-nonblocking?(sock-fd)) =>
            pause-before-retry("connect", deadline, timeout);
            loop();
          otherwise =>
            unix-socket-error("connect", errno: errno);
        end case;
      end iterate;
    end;
  cleanup
    if (restore-blocking?)
      descriptor-nonblocking?(sock-fd) := #f;
    end;
  end;
end function;

define method resolve-host
    (name :: <string>) => (addresses :: <sequence>)
  // Don't look up something that is already an IP address.
  let class = case
                member?(':', name) => <ipv6-address>;
                every?(rcurry(member?, "0123456789."), name) => <ipv4-address>;
                otherwise => #f;
              end;
  let addr = class & make(class, string: name);
  if (addr & addr.address-bytes)
    list(addr)
  else
    let infos = get-address-info(name, #f);
    remove-duplicates!(map(address-info-socket-address, infos),
                       test: address-equal?)
  end
end method;


// Not sure if we'll need this in the long run. Could have get-address-info return
// <socket-address>s directly and skip this.
define primary class <address-info> (<object>)
  constant slot address-info-socket-address :: <socket-address>,
    required-init-keyword: socket-address:;
end class;

define macro with-c-string-or-null
    { with-c-string-or-null (?c-string:name = ?string:name) ?:body end }
 => { local method doit (?c-string) ?body end;
      if (?string)
        with-c-string (?c-string = ?string)
          doit(?c-string)
        end
      else
        doit(null-pointer(<c-char*>))
      end
    }
end macro;

define method get-address-info
    (hostname :: false-or(<string>),
     servname :: false-or(<string>),
     #key family-hint   :: <integer> = $af-unspec,
          socktype-hint :: <integer> = 0,
          protocol-hint :: <integer> = 0,
          flags-hint    :: <integer> = 0)
 => (addresses :: <sequence>)
  with-stack-structure (hints :: <addrinfo*>)
    clear-memory!(hints, size-of(<addrinfo>));
    hints.ai-family   := family-hint;
    hints.ai-socktype := socktype-hint;
    hints.ai-protocol := protocol-hint;
    hints.ai-flags    := flags-hint;
    with-stack-structure (raw-infos :: <addrinfo**>)
      // A #f hostname or servname must be passed as NULL, not "". In particular a NULL
      // hostname means the loopback address, or the wildcard address with AI_PASSIVE.
      let status
        = with-c-string-or-null (c-host = hostname)
            with-c-string-or-null (c-serv = servname)
              c-clear-errno();
              c-getaddrinfo(c-host, c-serv, hints, raw-infos);
            end;
          end;
      if (status ~= 0)
        // raw-infos is not set on failure, so there's nothing to free.
        getaddrinfo-error(status, hostname, servname);
      end;
      let infos = make(<stretchy-vector>);
      block ()
        let info :: <addrinfo*> = raw-infos[0];
        while (~null-pointer?(info))
          let address
            = select (info.ai-family)
                $af-inet =>
                  let sin = pointer-cast(<sockaddr-in*>, info.ai-addr);
                  make(<ipv4-address>,
                       string: inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*)));
                $af-inet6 =>
                  make-ipv6-address(pointer-cast(<sockaddr-in6*>, info.ai-addr));
                otherwise =>
                  #f;           // Not an IP address; skip it.
              end;
          if (address)
            add!(infos, make(<address-info>, socket-address: address));
          end;
          info := info.ai-next;
        end while;
      cleanup
        c-freeaddrinfo(raw-infos[0]);
      end;
      infos
    end
  end
end method;

// Signal an <address-lookup-error> for a nonzero getaddrinfo return value. getaddrinfo
// doesn't set errno (except for EAI_SYSTEM) so unix-socket-error isn't appropriate here.
define function getaddrinfo-error
    (status :: <integer>, hostname :: false-or(<string>), servname :: false-or(<string>))
  let (errno, message)
    = if (status == $eai-system)
        let (errno, message) = last-error();
        values(errno,
               format-to-string("%s (error %d)", message | "unknown system error", errno))
      else
        values(#f, as(<byte-string>, c-gai-strerror(status)))
      end;
  let class = if (status == $eai-noname | status == $eai-nodata)
                <host-not-found-error>
              else
                <address-lookup-error>
              end;
  error(make(class,
             status: status,
             errno: errno,
             format-string: "getaddrinfo failed for host %= service %=: %s (status %d)",
             format-arguments: list(hostname, servname, message, status)));
end function;

// Implements the <closable-object>:common-extensions:common-dylan protocol.
//
// `abort?` has no effect on a socket, only on a <socket-stream>, which has buffered output to
// discard. This is the same as in Open Dylan's network library. To discard data that the OS
// hasn't sent yet, set $so-linger to 0 before closing.
//
// Closing a socket that is already closed does nothing. This matters because the OS
// reuses descriptor numbers: once a descriptor is closed the next socket or file opened,
// possibly by another thread, may get the same number, and closing it a second time
// would close that unrelated descriptor.
define method close (sock :: <socket>, #key abort? :: <boolean>) => ()
  let fd = sock.%descriptor;
  if (fd)
    // Forget the descriptor before calling close so that it is never closed twice, even
    // if close signals an error.
    sock.%descriptor := #f;
    // Don't retry if close is interrupted (EINTR). Linux, macOS and FreeBSD release the
    // descriptor even then, so a retry could close a descriptor that another thread has
    // just opened. (posix_close(fd, 0) would avoid the question, but isn't available on
    // macOS.)
    c-clear-errno();
    if (c-close(fd) < 0 & c-errno() ~== $eintr)
      unix-socket-error("close");
    end;
  end;
end method;

define enum-class <protocol-level> (<object>)
  constant slot protocol-level-value :: <uint>, required-init-keyword: value:;
  constant slot protocol-level-name :: <string>, required-init-keyword: name:;

  $ipproto-tcp(name: "IPPROTO_TCP", value: 6);
  $ipproto-udp(name: "IPPROTO_UDP", value: 17);
  $sol-socket (name: "SOL_SOCKET",  value: $c-sol-socket);
end enum-class;

ignore($protocol-level-instances);

// This is not a complete list of options. The values come from the platform-specific
// *-constants.dylan files; options that don't exist on the current platform have a
// value of #f and signal <socket-error> if used. Users may make their own instances
// of this class if needed, or call c-setsockopt.
define enum-class <socket-option> (<object>)
  constant slot socket-option-name :: <string>,
    required-init-keyword: name:;
  constant slot socket-option-level :: <protocol-level>,
    required-init-keyword: level:;
  // POSIX terminology for this is "name" even though it's an int, but we use "name" for
  // the string above and "value" here.
  constant slot socket-option-value :: false-or(<uint>),
    required-init-keyword: value:;
  constant slot socket-option-read-only? :: <boolean> = #f,
    init-keyword: read-only?:;
  // The C type of the option's value, which determines its Dylan type:
  //   #"int"     - an <integer>.
  //   #"timeval" - a timeout in seconds (a <real>), or #f for no timeout.
  //   #"linger"  - #f if lingering is off, otherwise the linger time (an <integer>).
  constant slot socket-option-type :: <socket-option-type> = #"int",
    init-keyword: type:;

  $udp-nocksum(name: "UDP_NOCKSUM", level: $ipproto-udp, value: $c-udp-nocksum);

  $tcp-nodelay           (name: "TCP_NODELAY",           level: $ipproto-tcp, value: $c-tcp-nodelay);
  $tcp-maxseg            (name: "TCP_MAXSEG",            level: $ipproto-tcp, value: $c-tcp-maxseg);
  $tcp-nopush            (name: "TCP_NOPUSH",            level: $ipproto-tcp, value: $c-tcp-nopush);
  $tcp-noopt             (name: "TCP_NOOPT",             level: $ipproto-tcp, value: $c-tcp-noopt);
  $tcp-keepalive         (name: "TCP_KEEPALIVE",         level: $ipproto-tcp, value: $c-tcp-keepalive);
  $tcp-keepidle          (name: "TCP_KEEPIDLE",          level: $ipproto-tcp, value: $c-tcp-keepidle);
  $tcp-connectiontimeout (name: "TCP_CONNECTIONTIMEOUT", level: $ipproto-tcp, value: $c-tcp-connectiontimeout);
  $persist-timeout       (name: "PERSIST_TIMEOUT",       level: $ipproto-tcp, value: $c-persist-timeout);
  $tcp-rxt               (name: "TCP_RXT_CONNDROPTIME",  level: $ipproto-tcp, value: $c-tcp-rxt);
  $tcp-rxt-findrop       (name: "TCP_RXT_FINDROP",       level: $ipproto-tcp, value: $c-tcp-rxt-findrop);
  $tcp-keepintvl         (name: "TCP_KEEPINTVL",         level: $ipproto-tcp, value: $c-tcp-keepintvl);
  $tcp-keepcnt           (name: "TCP_KEEPCNT",           level: $ipproto-tcp, value: $c-tcp-keepcnt);
  $tcp-sendmoreacks      (name: "TCP_SENDMOREACKS",      level: $ipproto-tcp, value: $c-tcp-sendmoreacks);
  $tcp-enable-ecn        (name: "TCP_ENABLE_ECN",        level: $ipproto-tcp, value: $c-tcp-enable-ecn);
  $tcp-fastopen          (name: "TCP_FASTOPEN",          level: $ipproto-tcp, value: $c-tcp-fastopen);
  $tcp-connection-info   (name: "TCP_CONNECTION_INFO",   level: $ipproto-tcp, value: $c-tcp-connection-info);
  $tcp-notsent-lowat     (name: "TCP_NOTSENT_LOWAT",     level: $ipproto-tcp, value: $c-tcp-notsent-lowat);

  // https://pubs.opengroup.org/onlinepubs/9799919799/functions/V2_chap02.html#tag_16_10_16
  $so-acceptconn(name: "SO_ACCEPTCONN", level: $sol-socket, value: $c-so-acceptconn, read-only?: #t);
  $so-broadcast (name: "SO_BROADCAST",  level: $sol-socket, value: $c-so-broadcast);
  $so-debug     (name: "SO_DEBUG",      level: $sol-socket, value: $c-so-debug);
//$so-domain    (name: "SO_DOMAIN",     level: $sol-socket, value: ???, read-only?: #t); // Not on macOS
  $so-dontroute (name: "SO_DONTROUTE",  level: $sol-socket, value: $c-so-dontroute);
  $so-error     (name: "SO_ERROR",      level: $sol-socket, value: $c-so-error, read-only?: #t);
  $so-keepalive (name: "SO_KEEPALIVE",  level: $sol-socket, value: $c-so-keepalive);
  $so-linger    (name: "SO_LINGER",     level: $sol-socket, value: $c-so-linger, type: #"linger");
  $so-linger-sec(name: "SO_LINGER_SEC", level: $sol-socket, value: $c-so-linger-sec, type: #"linger");
  $so-oobinline (name: "SO_OOBINLINE",  level: $sol-socket, value: $c-so-oobinline);
//$so-protocol  (name: "SO_PROTOCOL",   level: $sol-socket, value: ???, read-only?: #t); // Not on macOS
  $so-reuseaddr (name: "SO_REUSEADDR",  level: $sol-socket, value: $c-so-reuseaddr);
  $so-sndbuf    (name: "SO_SNDBUF",     level: $sol-socket, value: $c-so-sndbuf);
  $so-rcvbuf    (name: "SO_RCVBUF",     level: $sol-socket, value: $c-so-rcvbuf);
  $so-sndlowat  (name: "SO_SNDLOWAT",   level: $sol-socket, value: $c-so-sndlowat);
  $so-rcvlowat  (name: "SO_RCVLOWAT",   level: $sol-socket, value: $c-so-rcvlowat);
  // These have no effect on the descriptors of <socket> objects, which are in
  // non-blocking mode. Use socket-timeout instead.
  $so-sndtimeo  (name: "SO_SNDTIMEO",   level: $sol-socket, value: $c-so-sndtimeo, type: #"timeval");
  $so-rcvtimeo  (name: "SO_RCVTIMEO",   level: $sol-socket, value: $c-so-rcvtimeo, type: #"timeval");
  $so-type      (name: "SO_TYPE",       level: $sol-socket, value: $c-so-type, read-only?: #t);
end enum-class;

ignore($socket-option-instances);

define function check-option-supported (option :: <socket-option>) => (value :: <uint>)
  option.socket-option-value
    | socket-error("%s option %s is not supported on this platform",
                   option.socket-option-level.protocol-level-name,
                   option.socket-option-name)
end function;

define method socket-option
    (sock-fd :: <uint>, option :: <socket-option>) => (value)
  let option-name = check-option-supported(option);
  let level = option.socket-option-level.protocol-level-value;
  select (option.socket-option-type)
    #"int" =>
      with-stack-structure (option-value :: <c-int*>)
        with-stack-structure (option-len :: <socklen-t*>)
          pointer-value(option-len) := size-of(<c-int>);
          with-unix-socket-error ("getsockopt")
            c-getsockopt(sock-fd, level, option-name, option-value, option-len)
          end;
        end;
        pointer-value(option-value)
      end;
    #"linger" =>
      with-stack-structure (linger :: <linger*>)
        with-stack-structure (option-len :: <socklen-t*>)
          pointer-value(option-len) := size-of(<linger>);
          with-unix-socket-error ("getsockopt")
            c-getsockopt(sock-fd, level, option-name, linger, option-len)
          end;
        end;
        linger.linger-onoff ~= 0 & linger.linger-linger
      end;
    #"timeval" =>
      with-stack-structure (microseconds :: <c-signed-long*>)
        with-unix-socket-error ("getsockopt")
          c-get-timeval-option(sock-fd, level, option-name, microseconds)
        end;
        let usec = pointer-value(microseconds);
        usec ~= 0 & usec / 1.0d6
      end;
  end select
end method;

define method socket-option-setter
    (new-value, sock-fd :: <uint>, option :: <socket-option>)
 => (new-value)
  let option-name = check-option-supported(option);
  let level = option.socket-option-level.protocol-level-value;
  if (option.socket-option-read-only?)
    socket-error("%s option %s is read-only",
                 option.socket-option-level.protocol-level-name,
                 option.socket-option-name);
  end;
  local method invalid-value ()
          socket-error("invalid value for %s option %s: %=",
                       option.socket-option-level.protocol-level-name,
                       option.socket-option-name, new-value);
        end method;
  select (option.socket-option-type)
    #"int" =>
      instance?(new-value, <integer>) | invalid-value();
      with-stack-structure (option-value :: <c-int*>)
        pointer-value(option-value) := new-value;
        with-unix-socket-error ("setsockopt")
          c-setsockopt(sock-fd, level, option-name, option-value, size-of(<c-int>))
        end;
      end;
    #"linger" =>
      instance?(new-value, false-or(<uint>)) | invalid-value();
      with-stack-structure (linger :: <linger*>)
        linger.linger-onoff := iff(new-value, 1, 0);
        linger.linger-linger := new-value | 0;
        with-unix-socket-error ("setsockopt")
          c-setsockopt(sock-fd, level, option-name, linger, size-of(<linger>))
        end;
      end;
    #"timeval" =>
      if (new-value & ~(instance?(new-value, <real>) & new-value >= 0))
        invalid-value();
      end;
      // A timeout that rounds to 0 microseconds would mean no timeout, so round up.
      let usec = iff(new-value, ceiling(new-value * 1000000), 0);
      with-unix-socket-error ("setsockopt")
        c-set-timeval-option(sock-fd, level, option-name, usec)
      end;
  end select;
  new-value
end method;
