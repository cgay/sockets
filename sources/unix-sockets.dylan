Module: sockets-impl


// Socket code that applies to all Unix flavors.  This code provides a Unix-specific
// interface that is slightly higher-level than the C-FFI API in two main ways:
//
// (1) It signals errors instead of returning -1 or other integer error value.
// (2) It accepts and returns <socket-address> objects instead of requiring the use of
//     <sockaddr*> et al.


// Darwin. TODO: platforms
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
      values(errno, "bug: couldn't get error message; strerror_r returned %d", res)
    end
  end
end function;

define function unix-socket-error
    (class :: subclass(<socket-error>), syscall-name :: <string>)
  let (errno, message) = last-error();
  error(make(class,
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
        unix-socket-error(<socket-error>, ?syscall-name);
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

define method make
    (class == <unix-tcp-server-socket>, #rest initargs,
     #key descriptor, address :: <ip-address>, port :: <port> = 0,
          backlog :: <uint> = $somaxconn)
 => (sock :: <unix-tcp-server-socket>)
  let sd = descriptor
    | socket(address.address-family, $sock-stream, $af-unspec);
  bind(sd, address, port);
  listen(sd, backlog: backlog);
  apply(next-method, class, descriptor: sd, port: port, initargs)
end method;

define class <unix-tcp-client-socket> (<tcp-client-socket>) end;

define method make
    (class == <unix-tcp-client-socket>, #rest initargs,
     #key descriptor, address :: <ip-address>, port)
 => (sock :: <unix-tcp-client-socket>)
  let sd = descriptor
    | socket(address.address-family, $sock-stream, $af-unspec);
  if (~descriptor)
    // This socket is being created by an end user, not by `accept`.
    connect(sd, address, port: port);
  end;
  apply(next-method, class, descriptor: sd, initargs)
end method;

define class <unix-udp-server-socket> (<udp-server-socket>) end;

define method make
    (class == <unix-udp-server-socket>, #rest initargs,
     #key descriptor, address :: <ip-address>, port :: <port> = 0,
          backlog :: <uint> = $somaxconn)
 => (sock :: <unix-udp-server-socket>)
  let sd = descriptor
    | socket(address.address-family, $sock-dgram, $af-unspec);
  bind(sd, address, port);
  apply(next-method, class, descriptor: sd, port: port, initargs)
end method;

define class <unix-udp-client-socket> (<udp-client-socket>) end;

define method make
    (class == <unix-udp-client-socket>, #rest initargs,
     #key descriptor, address :: <ip-address>, port)
 => (sock :: <unix-udp-client-socket>)
  let sd = descriptor
    | socket(address.address-family, $sock-dgram, $af-unspec);
  // TODO: this is copied from <unix-tcp-client-socket> and we surely don't want to call
  // connect here?  What do we want?  When do we want it?
  if (~descriptor)
    // This socket is being created by an end user, not by `accept`.
    connect(sd, address, port: port);
  end;
  apply(next-method, class, descriptor: sd, initargs)
end method;

define generic address-family (addr :: <socket-address>) => (family :: <integer>);

define method address-family (addr :: <ipv4-address>) => (family :: <integer>)
  $af-inet
end method;

define method address-family (addr :: <ipv6-address>) => (family :: <integer>)
  $af-inet6
end method;

define method address-family (addr :: <unix-address>) => (family :: <integer>)
  $af-unix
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
                 format-string: "inet_pton could not parse %s as an IPv4 or IPv6 address",
                 format-arguments: list(src)));
    otherwise =>
      unix-socket-error(<invalid-ip-address>, "inet_pton");
  end;
end function;

// TODO: there's duplication in bind and accept that we could eliminate with a macro. If
// there's a 3rd case it's probably worth it.

define generic bind
    (socket :: <integer>, address :: <socket-address>, port :: <port>)
 => ();

define method bind
    (sock-fd :: <integer>, addr :: <unix-address>, port :: <port>) => ()
  with-stack-structure (sun :: <sockaddr-un*>)
    sun.sun-family := $af-unix;
    sun.sun-path := addr.address-path;
    c-clear-errno();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sun), size-of(<sockaddr-un>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end
end method;

define method bind
    (sock-fd :: <integer>, addr :: <ipv4-address>, port :: <port>) => ()
  with-stack-structure (sin :: <sockaddr-in*>)
    sin.sin-family := $af-inet;
    sin.sin-port := c-htons(port);
    inet-pton(addr, pointer-cast(<c-char*>, sin.sin-addr*));
    c-clear-errno();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sin), size-of(<sockaddr-in>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end
end method;

define method bind
    (sock-fd :: <integer>, addr :: <ipv6-address>, port :: <port>) => ()
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    sin6.sin6-family := $af-inet6;
    sin6.sin6-port := c-htons(port);
    inet-pton(addr, sin6.sin6-addr*);
    c-clear-errno();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sin6), size-of(<sockaddr-in6>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end;
end method;

define function posix-accept
    (sock-fd :: <integer>)
 => (peer-fd :: <integer>, peer-addr :: <socket-address>, peer-port :: <port>)
  with-stack-structure (peer-sockaddr :: <sockaddr*>)
    clear-memory!(peer-sockaddr, size-of(<sockaddr>));
    with-stack-structure (peer-sockaddr-size :: <c-int*>)
      pointer-value(peer-sockaddr-size) := size-of(<sockaddr>);
      let peer-fd
        = with-unix-socket-error ("accept")
            c-accept(sock-fd, peer-sockaddr, peer-sockaddr-size)
          end;
      select (peer-sockaddr.sa-family)
        $af-unix =>
          // For UNIX sockets there is no peer info so we make a fake address, which
          // should never be used other than for display (e.g. logging).
          values(peer-fd,
                 make(<unix-address>,
                      string: "[unix]"),
                 0);
        $af-inet =>
          let sin = pointer-cast(<sockaddr-in*>, peer-sockaddr);
          values(peer-fd,
                 make(<ipv4-address>,
                      string: inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*))),
                 c-ntohs(sin.sin-port));
        $af-inet6 =>
          let sin6 = pointer-cast(<sockaddr-in6*>, peer-sockaddr);
          values(peer-fd,
                 make(<ipv6-address>,
                      string: inet-ntop($af-inet6, sin6.sin6-addr*)),
                 c-ntohs(sin6.sin6-port));
        otherwise =>
          socket-error("unexpected address family (%d) in peer address returned"
                         " by accept", peer-sockaddr.sa-family);
      end
    end
  end
end function;

define method %socket-port
    (sock-fd :: <uint>) => (port :: <port>)
  // We use an IPv6 structure so that it's big enough to hold all addresses, but since
  // we're only after the port this probably isn't strictly necessary. Seemed safer.
  // Should we be using sockaddr_storage instead?
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    clear-memory!(sin6, size-of(<sockaddr-in6*>));
    with-stack-structure (address-len :: <socklen-t*>)
      pointer-value(address-len) := size-of(<sockaddr-in6*>);
      with-unix-socket-error ("getsockname")
        c-getsockname(sock-fd, sin6, address-len);
      end;
    end;
    c-ntohs(sin6.sin6-port)
  end
end method;

// This takes care to read exactly once if _end is #f or until _end - start bytes have
// been read.
define method read-bytes
    (sock-fd :: <uint>, buffer :: <bytes>, #key start :: <uint> = 0, end: _end :: <uint?>)
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  let flags = 0;                // TODO
  let buflen = buffer.size;
  let want = _end & (_end - start);
  iterate loop (bpos = start, got = 0)
    if (got > 0 & (~want | got >= want))
      values(got, #f, #f)
    else
      let n = with-unix-socket-error ("recv")
                let address = byte-storage-offset-address(buffer, bpos);
                c-recv(sock-fd, address, (want | buflen) - got, flags)
              end;
      if (n == 0)
        values(got, #f, #f)  // socket closed
      else
        loop(bpos + n, got + n)
      end
    end
  end
end method;

// UDP server sockets call POSIX readfrom.
// TODO: Provide a way to read from a datagram socket without allocating a <socket-address>.
//       Just add a want-address? keyword?
define method read-bytes
    (sock :: <udp-server-socket>, buffer :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = buffer.size)
 => (nbytes :: <uint>, peer-addr :: <socket-address>, peer-port :: <port>)
  let flags = 0;                // TODO
  with-stack-structure (storage :: <sockaddr-storage*>)
    clear-memory!(storage, size-of(<sockaddr-storage>));
    let (storage-class, pointer-type, addr-getter, port-getter)
      = select (sock.socket-address by instance?)
          <ipv4-address> =>
            values(<sockaddr-in>, <sockaddr-in*>, sin-addr*, sin-port);
          <ipv6-address> =>
            values(<sockaddr-in6>, <sockaddr-in6*>, sin6-addr*, sin6-port);
          // TODO: <unix-address>
        end;
    let sockaddr = pointer-cast(pointer-type, storage);
    with-stack-structure (sockaddr-len :: <socklen-t*>)
      pointer-value(sockaddr-len) := size-of(storage-class);
      let nbytes
        = with-unix-socket-error ("recvfrom")
            let address = byte-storage-offset-address(buffer, start);
            c-recvfrom(sock.socket-descriptor, address, epos - start, flags,
                       sockaddr, sockaddr-len)
          end;
      let address
        = inet-ntop(sock.socket-address.address-family,
                    addr-getter(sockaddr));
      values(nbytes,
             make(<socket-address>, string: address),
             c-ntohs(port-getter(sockaddr)))
    end
  end
end method;

define method write-bytes
    (sock-fd :: <uint>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size,
          address :: <socket-address?>, port :: <port?>)
 => ()
  let flags = 0;                // TODO
  iterate loop (sent :: <integer> = 0, remaining = epos - start)
    if (remaining > 0)
      let offset-address = byte-storage-offset-address(bytes, start + sent);
      // TODO: if this errs we might want to put the total number of bytes sent into the
      //       error.
      let n = if (address & port)
                // TODO: with-sockaddr (address, port)
                with-stack-structure (storage :: <sockaddr-storage*>)
                  clear-memory!(storage, size-of(<sockaddr-storage*>));
                  select (address by instance?)
                    <ipv4-address> =>
                      let address :: <ipv4-address> = address;
                      let sockaddr = pointer-cast(<sockaddr-in*>, storage);
                      sockaddr.sin-len    := size-of(<sockaddr-in>);
                      sockaddr.sin-family := $af-inet;
                      sockaddr.sin-port   := c-htons(port);
                      format-out(" IPv4 address: %=\n", address); force-out();
                      inet-pton(address, pointer-cast(<c-char*>, sockaddr.sin-addr*));
                      with-unix-socket-error ("sendto")
                        c-sendto(sock-fd, offset-address, remaining, flags,
                                 sockaddr, sockaddr.sin-len)
                      end;
                    <ipv6-address> =>
                      let address :: <ipv6-address> = address;
                      let sockaddr = pointer-cast(<sockaddr-in6*>, storage);
                      sockaddr.sin6-len    := size-of(<sockaddr-in6>);
                      sockaddr.sin6-family := $af-inet6;
                      sockaddr.sin6-port   := c-htons(port);
                      format-out(" IPv6 address: %=\n", address); force-out();
                      inet-pton(address, pointer-cast(<c-char*>, sockaddr.sin6-addr*));
                      with-unix-socket-error ("sendto")
                        c-sendto(sock-fd, offset-address, remaining, flags,
                                 sockaddr, sockaddr.sin6-len)
                      end;
                    <unix-address> =>
                      let sockaddr = pointer-cast(<sockaddr-un*>, storage);
                      sockaddr.sun-len := size-of(<sockaddr-un>);
                      sockaddr.sun-family := $af-unix;
                      copy-bytes!(sockaddr.sun-path, address.address-path, address.address-path.size);
                      with-unix-socket-error ("sendto")
                        c-sendto(sock-fd, offset-address, remaining, flags,
                                 sockaddr, sockaddr.sun-len)
                      end;
                  end;
                end
              else
                with-unix-socket-error ("send")
                  c-send(sock-fd, offset-address, remaining, flags)
                end
              end;
      loop(sent + n, remaining - n);
    end;
  end;
end method;

define generic connect (sock-fd :: <integer>, addr :: <socket-address>, #key) => ();

define method connect (sock-fd :: <integer>, addr :: <unix-address>, #key) => ()
  with-stack-structure (sun :: <sockaddr-un*>)
    sun.sun-family := $af-unix;
    sun.sun-path := addr.address-path;
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sun, size-of(<sockaddr-un>));
    end;
  end;
end method;

define method connect
    (sock-fd :: <integer>, addr :: <ipv4-address>, #key port :: <port>) => ()
  with-stack-structure (sin :: <sockaddr-in*>)
    sin.sin-family := $af-inet;
    sin.sin-port := c-htons(port);
    inet-pton(addr, pointer-cast(<c-char*>, sin.sin-addr*));
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sin, size-of(<sockaddr-in>));
    end;
  end;
end method;

define method connect
    (sock-fd :: <integer>, addr :: <ipv6-address>, #key port :: <port>) => ()
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    sin6.sin6-family := $af-inet6;
    sin6.sin6-port := c-htons(port);
    inet-pton(addr, sin6.sin6-addr*);
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sin6, size-of(<sockaddr-in6>));
    end;
  end;
end method;

define method resolve-host
    (name :: <string>) => (host :: <host-address>)
  // TODO: detect if `name` is a presentation address
  let infos = get-address-info(name, "");
  let addrs = remove-duplicates!(map(address-info-socket-address, infos),
                                 test: address-equal?);
  make(<host-address>,
       string: name,
       addresses: addrs)
end method;

// TODO: define method resolve-host (addr :: <ip-address>) => (host :: <host-address>)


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
      let res = with-c-string (host = hostname | "")
                  with-c-string (serv = servname | "")
                    c-getaddrinfo(host, serv, hints, raw-infos)
                  end;
                end;
      let infos = make(<stretchy-vector>);
      let info :: <addrinfo*> = raw-infos[0];
      while (~null-pointer?(info))
        let family = info.ai-family;
        let ip-addr
          = pointer-cast(<c-char*>,
                         select (family)
                           $af-inet => sin-addr*(pointer-cast(<sockaddr-in*>, info.ai-addr));
                           $af-inet6 => sin6-addr*(pointer-cast(<sockaddr-in6*>, info.ai-addr));
                         end);
        let address = make(<socket-address>,
                            string: inet-ntop(family, ip-addr),
                            port: addrinfo-port(info));
        add!(infos, make(<address-info>,
                         family: family,
                         socket-type: info.ai-socktype,
                         protocol: info.ai-protocol,
                         socket-address: address,
                         canonical-name: ensure-dylan-string(info.ai-canonname)));
        info := info.ai-next;
      end while;
      c-freeaddrinfo(raw-infos[0]);
      infos
    end
  end
end method;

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


// Implements the <closable-object> protocol.  `abort?` is handled by more specific
// socket classes, i.e., <tcp-client-socket>.
define method close (sock :: <socket>, #key abort? :: <boolean>) => ()
  with-unix-socket-error ("close")
    c-close(sock.socket-descriptor)
  end;
end method;

define enum-class <protocol-level> (<object>)
  constant slot protocol-level-value :: <uint>, required-init-keyword: value:;
  constant slot protocol-level-name :: <string>, required-init-keyword: name:;

  $ipproto-tcp(name: "IPPROTO_TCP", value: 6);
  $ipproto-udp(name: "IPPROTO_UDP", value: 17);
  $sol-socket (name: "SOL_SOCKET",  value: #xffff);
end enum-class;

ignore($protocol-level-instances);

// This is not a complete list of options and it may not be the same on all platforms.
// Users may make their own instances of this class if needed, or call c-setsockopt.
define enum-class <socket-option> (<object>)
  constant slot socket-option-name :: <string>,
    required-init-keyword: name:;
  constant slot socket-option-level :: <protocol-level>,
    required-init-keyword: level:;
  constant slot socket-option-value :: <uint>, // option "name" in POSIX terminology
    required-init-keyword: value:;
  constant slot socket-option-read-only? :: <boolean> = #f,
    init-keyword: read-only?:;

  $udp-nocksum(name: "UDP_NOCKSUM", level: $ipproto-udp, value: 1);

  $tcp-nodelay           (name: "TCP_NODELAY",           level: $ipproto-tcp, value: #x01);
  $tcp-maxseg            (name: "TCP_MAXSEG",            level: $ipproto-tcp, value: #x02);
  $tcp-nopush            (name: "TCP_NOPUSH",            level: $ipproto-tcp, value: #x04);
  $tcp-noopt             (name: "TCP_NOOPT",             level: $ipproto-tcp, value: #x08);
  $tcp-keepalive         (name: "TCP_KEEPALIVE",         level: $ipproto-tcp, value: #x10);
  $tcp-connectiontimeout (name: "TCP_CONNECTIONTIMEOUT", level: $ipproto-tcp, value: #x20);
  $persist-timeout       (name: "PERSIST_TIMEOUT",       level: $ipproto-tcp, value: #x40);
  $tcp-rxt               (name: "TCP_RXT_CONNDROPTIME",  level: $ipproto-tcp, value: #x80);
  $tcp-rxt-findrop       (name: "TCP_RXT_FINDROP",       level: $ipproto-tcp, value: #x100);
  $tcp-keepintvl         (name: "TCP_KEEPINTVL",         level: $ipproto-tcp, value: #x101);
  $tcp-keepcnt           (name: "TCP_KEEPCNT",           level: $ipproto-tcp, value: #x102);
  $tcp-sendmoreacks      (name: "TCP_SENDMOREACKS",      level: $ipproto-tcp, value: #x103);
  $tcp-enable-ecn        (name: "TCP_ENABLE_ECN",        level: $ipproto-tcp, value: #x104);
  $tcp-fastopen          (name: "TCP_FASTOPEN",          level: $ipproto-tcp, value: #x105);
  $tcp-connection-info   (name: "TCP_CONNECTION_INFO",   level: $ipproto-tcp, value: #x106);
  $tcp-notsent-lowat     (name: "TCP_NOTSENT_LOWAT",     level: $ipproto-tcp, value: #x201);

  // https://pubs.opengroup.org/onlinepubs/9799919799/functions/V2_chap02.html#tag_16_10_16
  $so-acceptconn(name: "SO_ACCEPTCONN", level: $sol-socket, value: #x0002, read-only?: #t);
  $so-broadcast (name: "SO_BROADCAST",  level: $sol-socket, value: #x0020);
  $so-debug     (name: "SO_DEBUG",      level: $sol-socket, value: #x0001);
//$so-domain    (name: "SO_DOMAIN",     level: $sol-socket, value: ???, read-only?: #t); // Not on macOS
  $so-dontroute (name: "SO_DONTROUTE",  level: $sol-socket, value: #x0010);
  $so-error     (name: "SO_ERROR",      level: $sol-socket, value: #x1007, read-only?: #t);
  $so-keepalive (name: "SO_KEEPALIVE",  level: $sol-socket, value: #x0008);
  $so-linger    (name: "SO_LINGER",     level: $sol-socket, value: #x0080);
  $so-linger-sec(name: "SO_LINGER_SEC", level: $sol-socket, value: #x1080);
  $so-oobinline (name: "SO_OOBINLINE",  level: $sol-socket, value: #x0100);
//$so-protocol  (name: "SO_PROTOCOL",   level: $sol-socket, value: ???, read-only?: #t); // Not on macOS
  $so-reuseaddr (name: "SO_REUSEADDR",  level: $sol-socket, value: #x0004);
  $so-sndbuf    (name: "SO_SNDBUF",     level: $sol-socket, value: #x1001);
  $so-rcvbuf    (name: "SO_RCVBUF",     level: $sol-socket, value: #x1002);
  $so-sndlowat  (name: "SO_SNDLOWAT",   level: $sol-socket, value: #x1003);
  $so-rcvlowat  (name: "SO_RCVLOWAT",   level: $sol-socket, value: #x1004);
  $so-sndtimeo  (name: "SO_SNDTIMEO",   level: $sol-socket, value: #x1005);
  $so-rcvtimeo  (name: "SO_RCVTIMEO",   level: $sol-socket, value: #x1006);
  $so-type      (name: "SO_TYPE",       level: $sol-socket, value: #x1008, read-only?: #t);
end enum-class;

ignore($socket-option-instances);

// TODO: So far we only support integer-valued socket options.
//       Should at least support "struct linger" and "struct timeval".

define method socket-option
    (sock-fd :: <uint>, option :: <socket-option>) => (value)
  with-stack-structure (option-value :: <c-int*>)
    with-stack-structure (option-len :: <socklen-t*>)
      pointer-value(option-len) := size-of(<c-int>);
      with-unix-socket-error ("getsockopt")
        c-getsockopt(sock-fd,
                     option.socket-option-level.protocol-level-value,
                     option.socket-option-value, // "option_name"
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
                   option.socket-option-value, // "option_name"
                   option-value,
                   size-of(<c-int>))
    end;
  end;
end method;
