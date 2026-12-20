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
  $erange = 34 "ERANGE";
end enum;

define function last-error () => (errno :: <integer>, message :: false-or(<string>))
  let errno = c-errno();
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

// Signal an error for the current errno value. If class is not supplied it is chosen
// based on errno.
define function unix-socket-error
    (syscall-name :: <string>, #key class :: false-or(subclass(<socket-error>)))
  let (errno, message) = last-error();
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

define method socket-address-info (sock :: <socket>)
  socket-address-info(sock.socket-address)
end method;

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
    // If a descriptor was provided (e.g., by `accept`) the socket is already connected.
    let connect? = ~descriptor;
    if (connect?)
      sock.%descriptor
        := socket(sock.socket-address.address-family, $sock-stream, $af-unspec);
    end;
    next-method();
    if (connect?)
      connect(sock.%descriptor, sock.socket-address, sock.socket-port);
    end;
  end;
end method;

define class <unix-udp-server-socket> (<udp-server-socket>) end;

define method initialize
    (sock :: <unix-udp-server-socket>, #key) => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    unless (sock.%descriptor)
      sock.%descriptor
        := socket(sock.socket-address.address-family, $sock-dgram, $af-unspec);
    end;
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
    unless (sock.%descriptor)
      sock.%descriptor
        := socket(sock.socket-address.address-family, $sock-dgram, $af-unspec);
    end;
    connect(sock.%descriptor, sock.socket-address, sock.socket-port);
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
    ensure-dylan-string(presentation-address)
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

define function bind
    (sock-fd :: <integer>, addr :: <socket-address>, port :: <port?>) => ()
  with-sockaddr (sockaddr, ptr-type = addr, port)
    with-unix-socket-error ("bind")
      c-bind(sock-fd, sockaddr, size-of(referenced-type(ptr-type)))
    end
  end;
end function;

define function posix-accept
    (sock-fd :: <integer>)
 => (peer-fd :: <integer>, peer-addr :: <socket-address>, peer-port :: <port>)
  with-stack-structure (storage :: <sockaddr-storage*>)
    clear-memory!(storage, size-of(<sockaddr-storage>));
    with-stack-structure (storage-size :: <c-int*>)
      pointer-value(storage-size) := size-of(<sockaddr-storage>);
      let peer-fd
        = with-unix-socket-error ("accept")
            c-accept(sock-fd, storage, storage-size)
          end;
      select (storage.ss-family)
        $af-unix =>
          // For UNIX sockets there is no peer info so we make a fake address, which
          // should never be used other than for display (e.g. logging).
          values(peer-fd,
                 make(<unix-address>, string: "unix"),
                 0);
        $af-inet =>
          let sin = pointer-cast(<sockaddr-in*>, storage);
          values(peer-fd,
                 make(<ipv4-address>,
                      string: inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*))),
                 c-ntohs(sin.sin-port));
        $af-inet6 =>
          let sin6 = pointer-cast(<sockaddr-in6*>, storage);
          values(peer-fd,
                 make(<ipv6-address>,
                      string: inet-ntop($af-inet6, sin6.sin6-addr*)),
                 c-ntohs(sin6.sin6-port));
        otherwise =>
          socket-error("unexpected address family (%d) in peer address returned"
                         " by accept", storage.ss-family);
      end
    end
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
    end;
    select (storage.ss-family)
      $af-inet =>
        let sin = pointer-cast(<sockaddr-in*>, storage);
        let char* = pointer-cast(<c-char*>, sin.sin-addr*);
        values(make(<socket-address>, string: inet-ntop($af-inet, char*)),
               c-ntohs(sin-port(pointer-cast(<sockaddr-in*>, storage))));
      $af-inet6 =>
        let sin6 = pointer-cast(<sockaddr-in6*>, storage);
        let char* = sin6.sin6-addr*;
        values(make(<socket-address>, string: inet-ntop($af-inet6, char*)),
               c-ntohs(sin6-port(pointer-cast(<sockaddr-in6*>, storage))));
      $af-unix =>
        values(make(<socket-address>,
                    string: sun-path(pointer-cast(<sockaddr-un*>, storage))),
               0); // You probably shouldn't be asking for the port for unix domain socket.
    end
  end
end method;

// This method applies for TCP and UNIX sockets but has an override for UDP sockets to
// handle `peer-address` and `peer-port`.
define method receive-bytes
    (sock :: <socket>, #key count :: <uint?>, buffer)
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  if (buffer)
    socket-error("the buffer: argument to receive-bytes may only be used with a socket"
                   " descriptor; a <socket> always uses its own input buffer");
  end;
  receive-bytes(socket-descriptor(sock), count: count, buffer: sock.socket-input-buffer)
end method;

// Low-level version for socket descriptors, which have no buffer of their own, so the
// caller must pass one.
define method receive-bytes
    (sock-fd :: <uint>, #key count :: <uint?>, buffer :: false-or(<socket-buffer>))
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  let buf :: <socket-buffer>
    = buffer | socket-error("receive-bytes requires a buffer: argument when called"
                              " with a socket descriptor");
  // Make room for all `count` bytes up front (or at least one byte) so that we don't
  // repeatedly slide or grow the buffer inside the loop.
  buffer-ensure-space(buf, count: count);
  let flags = 0;                // TODO
  iterate loop (got :: <uint> = 0)
    if (got > 0 & (~count | got >= count))
      values(got, #f, #f)
    else
      if (buf.buffer-full-at-end?)
        buffer-ensure-space(buf);
      end;
      let n :: <integer>
        = with-unix-socket-error ("recv")
            // Re-read the buffer state each time because buffer-ensure-space may have
            // replaced the data vector or moved the data.
            let data :: <byte-vector> = buf.buffer-data;
            let epos :: <uint> = buf.buffer-epos;
            let available :: <uint> = data.size - epos;
            with-object-byte-storage (address = data)
              // Take care here not to request more than a TOTAL of `count` bytes, if
              // `count` was given, because (for example) if the MSG_WAITALL socket
              // option has been set and we request more than the user requests we
              // might block unexpectedly.
              let n = iff(count,
                          min(available, count - got),
                          available);
              c-recv(sock-fd, u%+(address, epos), n, flags)
            end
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

// UDP server sockets call POSIX recvfrom and return the peer address+port.  Each call
// receives exactly one datagram, which is appended to the input buffer at buffer-epos.
// If the datagram is larger than the free space in the buffer the excess is discarded by
// the OS, so `count` may be used to request a minimum amount of free space.
define method receive-bytes
    (sock :: <udp-server-socket>, #key count :: <uint?>, buffer)
 => (nbytes :: <uint>, peer-addr :: <socket-address>, peer-port :: <port>)
  if (buffer)
    socket-error("the buffer: argument to receive-bytes may only be used with a socket"
                   " descriptor; a <socket> always uses its own input buffer");
  end;
  let fd = socket-descriptor(sock);
  let buf :: <socket-buffer> = sock.socket-input-buffer;
  buffer-ensure-space(buf, count: count);
  let flags = 0;                // TODO
  with-stack-structure (storage :: <sockaddr-storage*>)
    clear-memory!(storage, size-of(<sockaddr-storage>));
    let (pointer-type, family, addr-getter, port-getter, _)
      = socket-address-info(sock);
    let sockaddr = pointer-cast(pointer-type, storage);
    with-stack-structure (sockaddr-len :: <socklen-t*>)
      pointer-value(sockaddr-len) := size-of(<sockaddr-storage>);
      let nbytes :: <integer>
        = with-unix-socket-error ("recvfrom")
            let data :: <byte-vector> = buf.buffer-data;
            let epos :: <uint> = buf.buffer-epos;
            let available :: <uint> = data.size - epos;
            with-object-byte-storage (address = data)
              c-recvfrom(fd, u%+(address, epos), available, flags,
                         pointer-cast(<sockaddr*>, storage), sockaddr-len)
            end
          end;
      buf.buffer-epos := buf.buffer-epos + nbytes;
      let address
        = inet-ntop(family, pointer-cast(<c-char*>, addr-getter(sockaddr)));
      values(nbytes,
             make(<socket-address>, string: address),
             c-ntohs(port-getter(sockaddr)))
    end
  end
end method;

define method send-bytes
    (sock-fd :: <uint>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size,
          address :: <socket-address?>, port :: <port?>)
 => ()
  let flags = 0;                // TODO
  iterate loop (sent :: <integer> = 0, remaining = epos - start)
    if (remaining > 0)
      // TODO: if this errs we might want to put the total number of bytes sent into the
      //       error.
      let n = if (address)
                with-sockaddr (sockaddr, ptr-type = address, port)
                  let sockaddr-len = size-of(referenced-type(ptr-type));
                  with-unix-socket-error ("sendto")
                    with-object-byte-storage (address = bytes)
                      let offset-address = u%+(address, start + sent);
                      c-sendto(sock-fd, offset-address, remaining, flags,
                               sockaddr, sockaddr-len);
                    end
                  end
                end
              else
                with-unix-socket-error ("send")
                  with-object-byte-storage (address = bytes)
                    let offset-address = u%+(address, start + sent);
                    c-send(sock-fd, offset-address, remaining, flags)
                  end
                end
              end;
      debug("send-bytes sent %d bytes", n);
      loop(sent + n, remaining - n);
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
  else
    sockaddr.sun-path := addr.address-string; // unix addresses have no port
  end;
end function;

define function connect
    (sock-fd :: <integer>, addr :: <socket-address>, port :: <port?>) => ()
  with-sockaddr (sockaddr, ptr-type = addr, port)
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sockaddr, size-of(referenced-type(ptr-type)))
    end;
  end;
end function;

define method resolve-host
    (name :: <string>) => (addresses :: <sequence>)
  // TODO: detect if `name` is a presentation address
  let infos = get-address-info(name, "");
  remove-duplicates!(map(address-info-socket-address, infos),
                     test: address-equal?)
end method;


// Not sure if we'll need this in the long run. Could have get-address-info return
// <socket-address>s directly and skip this.
define primary class <address-info> (<object>)
  constant slot address-info-family :: <uint>,
    required-init-keyword: family:;
  constant slot address-info-socket-type :: <uint>,
    required-init-keyword: socket-type:;
  constant slot address-info-protocol :: <uint>,
    required-init-keyword: protocol:;
  constant slot address-info-socket-address :: <socket-address>,
    required-init-keyword: socket-address:;
  constant slot address-info-canonical-name :: <string>,
    required-init-keyword: canonical-name:;
end class;

ignore(address-info-family, address-info-socket-type, address-info-protocol, address-info-canonical-name);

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
          let family = info.ai-family;
          let addr*
            = select (family)
                $af-inet  => sin-addr*(pointer-cast(<sockaddr-in*>, info.ai-addr));
                $af-inet6 => sin6-addr*(pointer-cast(<sockaddr-in6*>, info.ai-addr));
                otherwise => #f;  // Not an IP address; skip it.
              end;
          if (addr*)
            let address = make(<socket-address>,
                               string: inet-ntop(family, pointer-cast(<c-char*>, addr*)),
                               port: addrinfo-port(info));
            add!(infos, make(<address-info>,
                             family: family,
                             socket-type: info.ai-socktype,
                             protocol: info.ai-protocol,
                             socket-address: address,
                             canonical-name: ensure-dylan-string(info.ai-canonname)));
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
        values(#f, ensure-dylan-string(c-gai-strerror(status)))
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

define function addrinfo-port (info :: <addrinfo*>) => (port :: <port>)
  let sa = info.ai-addr;
  let family = sa.sa-family;
  c-ntohs(select (family)
            $af-inet  => sin-port(pointer-cast(<sockaddr-in*>, sa));
            $af-inet6 => sin6-port(pointer-cast(<sockaddr-in6*>, sa));
            otherwise => 0;
          end)
end function;


// This is me being lazy about figuring out exactly how to use <c-string> in the C-FFI. I
// should go back and figure out if this method can be avoided. --cgay
define generic ensure-dylan-string (stringy-thing) => (s :: <string>);

define method ensure-dylan-string (string :: <string>) => (s :: <string>)
  string
end method;

define method ensure-dylan-string (c-string :: <c-char*>) => (s :: <string>)
  ensure-dylan-string(pointer-cast(<c-string>, c-string))
end method;

define method ensure-dylan-string (c-string :: <c-string>) => (s :: <string>)
  as(<byte-string>, c-string)   // gonna go ahead and assume this does a copy.
end method;


// Implements the <closable-object>:common-extensions:common-dylan protocol.  `abort?` is
// handled by more specific socket classes, i.e., <tcp-client-socket>.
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
  $so-linger    (name: "SO_LINGER",     level: $sol-socket, value: $c-so-linger);
  $so-linger-sec(name: "SO_LINGER_SEC", level: $sol-socket, value: $c-so-linger-sec);
  $so-oobinline (name: "SO_OOBINLINE",  level: $sol-socket, value: $c-so-oobinline);
//$so-protocol  (name: "SO_PROTOCOL",   level: $sol-socket, value: ???, read-only?: #t); // Not on macOS
  $so-reuseaddr (name: "SO_REUSEADDR",  level: $sol-socket, value: $c-so-reuseaddr);
  $so-sndbuf    (name: "SO_SNDBUF",     level: $sol-socket, value: $c-so-sndbuf);
  $so-rcvbuf    (name: "SO_RCVBUF",     level: $sol-socket, value: $c-so-rcvbuf);
  $so-sndlowat  (name: "SO_SNDLOWAT",   level: $sol-socket, value: $c-so-sndlowat);
  $so-rcvlowat  (name: "SO_RCVLOWAT",   level: $sol-socket, value: $c-so-rcvlowat);
  $so-sndtimeo  (name: "SO_SNDTIMEO",   level: $sol-socket, value: $c-so-sndtimeo);
  $so-rcvtimeo  (name: "SO_RCVTIMEO",   level: $sol-socket, value: $c-so-rcvtimeo);
  $so-type      (name: "SO_TYPE",       level: $sol-socket, value: $c-so-type, read-only?: #t);
end enum-class;

ignore($socket-option-instances);

// TODO: So far we only support integer-valued socket options.
//       Should at least support "struct linger" and "struct timeval".

define function check-option-supported (option :: <socket-option>) => (value :: <uint>)
  option.socket-option-value
    | socket-error("%s option %s is not supported on this platform",
                   option.socket-option-level.protocol-level-name,
                   option.socket-option-name)
end function;

define method socket-option
    (sock-fd :: <uint>, option :: <socket-option>) => (value)
  let option-name = check-option-supported(option);
  with-stack-structure (option-value :: <c-int*>)
    with-stack-structure (option-len :: <socklen-t*>)
      pointer-value(option-len) := size-of(<c-int>);
      with-unix-socket-error ("getsockopt")
        c-getsockopt(sock-fd,
                     option.socket-option-level.protocol-level-value,
                     option-name,
                     option-value,
                     option-len)
      end;
    end;
    pointer-value(option-value)
  end
end method;

define method socket-option-setter
    (new-value :: <integer>, sock-fd :: <uint>, option :: <socket-option>)
 => (new-value)
  let option-name = check-option-supported(option);
  if (option.socket-option-read-only?)
    socket-error("%s option %s is read-only",
                 option.socket-option-level.protocol-level-name,
                 option.socket-option-name);
  end;
  with-stack-structure (option-value :: <c-int*>)
    pointer-value(option-value) := new-value;
    with-unix-socket-error ("setsockopt")
      c-setsockopt(sock-fd,
                   option.socket-option-level.protocol-level-value,
                   option-name,
                   option-value,
                   size-of(<c-int>))
    end;
  end;
end method;
