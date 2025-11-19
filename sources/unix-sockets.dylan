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
     #key descriptor, address :: <ip-address>, port :: <port>,
          backlog :: <uint> = $somaxconn)
 => (sock :: <unix-tcp-server-socket>)
  let sd = descriptor
    | socket(address.address-family, $sock-stream, $af-unspec);
  bind(sd, address, port);
  listen(sd, backlog: backlog);
  apply(next-method, class, descriptor: sd, initargs)
end method;

define class <unix-tcp-client-socket> (<tcp-client-socket>) end;

define method make
    (class == <unix-tcp-client-socket>, #rest initargs,
     #key descriptor, address :: <ip-address>, port)
 => (sock :: <unix-tcp-server-socket>)
  let sd = descriptor
    | socket(address.address-family, $sock-stream, $af-unspec);
  if (~descriptor)
    // This socket is being created by an end user, not by `accept`.
    connect(sd, address, port: port);
  end;
  apply(next-method, class, descriptor: sd, initargs)
end method;

define class <unix-udp-server-socket> (<udp-server-socket>) end;
define class <unix-udp-client-socket> (<udp-client-socket>) end;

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

define constant <bytes-buffer> = type-union(<bytes>, <machine-word>);

define function recv
    (sock-fd :: <integer>, buffer :: <bytes-buffer>, buflen :: <uint>,
     #key flags :: <integer> = 0)
 => (nbytes :: <integer>)
  with-unix-socket-error ("recv")
    // hack hack - I couldn't get `define simple-C-mapped-subtype <c-bytes>` (in
    // unix-c-ffi.dylan) to also export <bytes>.
    if (instance?(buffer, <bytes>))
      buffer := byte-storage-address(buffer);
    end;
    c-recv(sock-fd, buffer, buflen, flags)
  end
end function;

// The unix implementation of read-bytes:sockets.
define method %read-bytes
    (sock-fd :: <integer>, buffer :: <bytes>, bpos :: <uint>, epos :: <uint>,
     #key fill-buffer? :: <boolean>)
 => (bytes :: <bytes>, nbytes :: <uint>)
  let flags = 0;                // TODO
  let total = epos - bpos;
  let nbytes = 0;
  iterate loop ()
    if (nbytes < total)
      let n = recv(sock-fd,
                   byte-storage-offset-address(buffer, bpos),
                   total - nbytes,
                   flags: flags);
      if (n > 0)                // 0 means socket closed
        inc!(nbytes, n);
        inc!(bpos, n);
        if (fill-buffer?)
          loop()
        end
      end
    end
  end;
  values(buffer, nbytes)
end method;

define function send
    (sock-fd :: <integer>, buffer :: <bytes>,
     #key flags :: <integer> = 0,
          start: bpos :: <uint> = 0, end: epos :: <integer> = buffer.size)
 => (nbytes :: <integer>)       // -1 = error
  with-unix-socket-error ("send")
    c-send(sock-fd, byte-storage-offset-address(buffer, bpos), epos - bpos, flags)
  end
end function;

// The non-streaming interface exported from `sockets`.
define method write-bytes
    (sock :: <socket>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size)
 => ()
  let total-bytes = epos - start;
  let sent-bytes = 0;
  let bpos = start;
  while (sent-bytes < total-bytes)
    let n = send(sock.socket-descriptor, bytes, start: bpos, end: epos);
    format-out("write-bytes: sent %d of %d bytes\n", n, total-bytes); force-out();
    inc!(sent-bytes, n);
    inc!(bpos, n);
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
