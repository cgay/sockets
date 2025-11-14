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

// Creating a server socket automatically does socket(), bind(), listen() and leaves it
// ready to call accept().
define method make
    (class == <unix-tcp-server-socket>, #rest initargs,
     #key descriptor, address :: <ip-address>, backlog :: <uint> = $somaxconn)
 => (sock :: <unix-tcp-server-socket>)
  my-function(class, initargs);
  let sd = descriptor
    | socket(address.address-family, $sock-stream, $af-unspec);
  bind(sd, address);
  listen(sd, backlog: backlog);
  apply(next-method, class, descriptor: sd, initargs)
end method;

define not-inline function my-function (class, initargs)
  format-out("my-function(%s, %s)\n", class, initargs); force-out();
end;

define class <unix-tcp-client-socket> (<tcp-client-socket>) end;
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

define function sockaddr-to-ipv4-address
    (sin :: <sockaddr-in*>) => (ipv4 :: <ipv4-address>)
  make(<ipv4-address>,
       string: inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*)),
       port: c-ntohs(sin.sin-port))
end function;

define function sockaddr-to-ipv6-address
    (sin6 :: <sockaddr-in6*>) => (ipv6 :: <ipv6-address>)
  make(<ipv6-address>,
       string: inet-ntop($af-inet6, sin6.sin6-addr*),
       port: c-ntohs(sin6.sin6-port))
end function;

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

define function inet-ntop
    (address-family :: <integer>, addr :: <c-char*>) => (addr :: <string>)
  let length = select (address-family)
                 $af-inet => $inet-addrstrlen;
                 $af-inet6 => $inet6-addrstrlen
               end;
  let buffer = make(<byte-vector>, size: length, fill: 0);
  with-c-string (presentation-address = buffer)
    c-inet-ntop(address-family, addr, presentation-address, length);
    map-as(<string>, identity, presentation-address) // Convert <c-string> to <string>.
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
    (socket :: <integer>, address :: <socket-address>)
 => ();

define method bind
    (sock-fd :: <integer>, addr :: <unix-address>) => ()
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
    (sock-fd :: <integer>, addr :: <ipv4-address>) => ()
  with-stack-structure (sin :: <sockaddr-in*>)
    sin.sin-family := $af-inet;
    sin.sin-port := c-htons(addr.address-port);
    inet-pton(addr, pointer-cast(<c-char*>, sin.sin-addr*));
    c-clear-errno();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sin), size-of(<sockaddr-in>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end
end method;

define method bind
    (sock-fd :: <integer>, addr :: <ipv6-address>) => ()
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    sin6.sin6-family := $af-inet6;
    sin6.sin6-port := c-htons(addr.address-port);
    inet-pton(addr, sin6.sin6-addr*);
    c-clear-errno();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sin6), size-of(<sockaddr-in6>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end;
end method;

define function posix-accept
    (sock-fd :: <integer>)
 => (peer-fd :: <integer>, peer-addr :: <socket-address>)
  with-stack-structure (peer-addr :: <sockaddr*>)
    clear-memory!(peer-addr, size-of(<sockaddr>));
    with-stack-structure (peer-addr-size :: <c-int*>)
      pointer-value(peer-addr-size) := size-of(<sockaddr>);
      let peer-fd = with-unix-socket-error ("accept")
                      c-accept(sock-fd, peer-addr, peer-addr-size)
                    end;
      let peer-addr
        = select (peer-addr.sa-family)
            // For UNIX sockets there is no peer info so we make a fake address, which
            // should never be used other than for display (e.g. logging).
            $af-unix  => make(<unix-address>, string: "[unix]");
            $af-inet  => sockaddr-to-ipv4-address(pointer-cast(<sockaddr-in*>, peer-addr));
            $af-inet6 => sockaddr-to-ipv6-address(pointer-cast(<sockaddr-in6*>, peer-addr));
            otherwise =>
              socket-error("unexpected address family (%d) in peer address returned"
                             " by accept", peer-addr.sa-family);
          end;
      values(peer-fd, peer-addr)
    end
  end
end function;

define constant <bytes-buffer> = type-union(<bytes>, <machine-word>);

define function recv
    (sock-fd :: <integer>, buffer :: <bytes-buffer>, #key flags :: <integer> = 0)
 => (nbytes :: <integer>)
  with-unix-socket-error ("recv")
    c-recv(sock-fd, buffer, buffer.size, flags)
  end
end function;

// The unix implementation of read-bytes:sockets.
define method %read-bytes
    (sock-fd :: <integer>, buffer :: <bytes>, bpos :: <uint>, epos :: <uint>)
 => (bytes :: <bytes>, nbytes :: <uint>)
  let flags = 0;                // TODO
  let total = epos - bpos;
  let nbytes = 0;
  iterate loop ()
    if (nbytes < total)
      let n = recv(sock-fd,
                   byte-storage-offset-address(buffer, bpos),
                   total - nbytes, flags);
      if (n > 0)                // 0 means socket closed
        inc!(nbytes, n);
        inc!(bpos, n);
        loop()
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
    inc!(sent-bytes, n);
    inc!(bpos, n);
  end;
end method;

define generic connect (sock-fd :: <integer>, addr :: <socket-address>) => ();

define method connect (sock-fd :: <integer>, addr :: <unix-address>) => ()
  with-stack-structure (sun :: <sockaddr-un*>)
    sun.sun-family := $af-unix;
    sun.sun-path := addr.address-path;
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sun, size-of(<sockaddr-un>));
    end;
  end;
end method;

define method connect (sock-fd :: <integer>, addr :: <ipv4-address>) => ()
  with-stack-structure (sin :: <sockaddr-in*>)
    sin.sin-family := $af-inet;
    sin.sin-port := c-htons(addr.address-port);
    inet-pton(addr, pointer-cast(<c-char*>, sin.sin-addr*));
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sin, size-of(<sockaddr-in>));
    end;
  end;
end method;

define method connect (sock-fd :: <integer>, addr :: <ipv6-address>) => ()
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    sin6.sin6-family := $af-inet6;
    sin6.sin6-port := c-htons(addr.address-port);
    inet-pton(addr, sin6.sin6-addr*);
    with-unix-socket-error ("connect")
      c-connect(sock-fd, sin6, size-of(<sockaddr-in6>));
    end;
  end;
end method;
