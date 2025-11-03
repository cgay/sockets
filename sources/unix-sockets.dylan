Module: sockets-impl


// Socket code that applies to all Unix flavors.  This code provides a Unix-specific
// interface that is slightly higher-level than the C-FFI API in two main ways:
//
// (1) it signals <socket-error> instead of returning -1 or other integer error value.
// (2) it accepts and returns <socket-address> objects instead of requiring the use of
//     <sockaddr*> et al.


define constant $erange = 34;   // Darwin. TODO: platforms

define c-function c-errno
  c-name: "sockets_errno";
  result errnum :: <c-int>;
end c-function;

define c-function c-h-errno
  c-name: "sockets_h_errno";
  result errnum :: <c-int>;
end c-function;

define c-function c-strerror-r
  c-name: "strerror_r";
  parameter errnum :: <c-int>;
  parameter strerrbuf :: <c-string>;
  parameter buflen :: <c-size-t>;
  result status :: <c-int>;
end c-function;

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

define macro with-interrupt-repeat
    { with-interrupt-repeat ?:body end }
 => { iterate loop()
        let result = ?body;
        if(result < 0 & sockets-errno() == $EINTR)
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

define class <unix-tcp-server-socket> (<tcp-server-socket>)
end class;

define class <unix-tcp-client-socket> (<tcp-client-socket>)
end class;

define class <unix-udp-server-socket> (<udp-server-socket>)
end class;

define class <unix-udp-client-socket> (<udp-client-socket>)
end class;

define generic socket-address-family (addr :: <socket-address>) => (family :: <integer>);

define method socket-address-family
    (addr :: <ipv4-socket-address>) => (family :: <integer>)
  $af-inet
end method;

define method socket-address-family
    (addr :: <ipv6-socket-address>) => (family :: <integer>)
  $af-inet6
end method;

define constant $inet-addrstrlen :: <integer> = 16; // includes '\0'

// e.g., ffff:ffff:ffff:ffff:ffff:ffff:255.255.255.255 plus '\0'
define constant $inet6-addrstrlen :: <integer> = 46;

define function sockaddr-to-ipv4-address
    (sin :: <sockaddr-in*>) => (ipv4 :: <ipv4-socket-address>)
  make(<ipv4-socket-address>,
       ip-address: inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*)),
       port: c-ntohs(sin.sin-port))
end function;

define function sockaddr-to-ipv6-address
    (sin6 :: <sockaddr-in6*>) => (ipv6 :: <ipv6-socket-address>)
  make(<ipv6-socket-address>,
       ip-address: inet-ntop($af-inet6, sin6.sin6-addr*),
       port: c-ntohs(sin6.sin6-port))
end function;

define function listen
    (sock-fd :: <integer>, #key backlog :: <integer> = $somaxconn) => ()
  if (-1 == c-listen(sock-fd, backlog))
    unix-socket-error(<socket-error>, "listen");
  end;
end function;

define function socket
    (address-family :: <integer>, socket-type :: <integer>, protocol :: <integer>)
 => (sock-fd :: <integer>)
  let sock-fd = c-socket(address-family, socket-type, protocol);
  if (-1 == sock-fd)
    unix-socket-error(<socket-error>, "socket");
  else
    sock-fd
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

define function inet-pton (src :: <socket-address>, dst :: <c-char*>) => ()
  let ip-address = src.socket-address-ip-address;
  let status
    = with-c-string (buffer = ip-address)
        c-inet-pton(src.socket-address-family, buffer, dst);
      end;
  select (status)
    1 => #f;                    // success, oddly enough
    0 =>
      error(make(<invalid-ip-address>,
                 format-string: "inet_pton could not parse %s as an IPv4 or IPv6 address",
                 format-arguments: list(ip-address)));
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
    (sock-fd :: <integer>, ipv4 :: <ipv4-socket-address>) => ()
  with-stack-structure (sin :: <sockaddr-in*>)
    sin.sin-family := $af-inet;
    sin.sin-port := c-htons(ipv4.socket-address-port);
    inet-pton(ipv4, pointer-cast(<c-char*>, sin.sin-addr*));
    format-out("bind(%d, %s:%d)\n", sock-fd, inet-ntop($af-inet, pointer-cast(<c-char*>, sin.sin-addr*)), c-ntohs(sin.sin-port));
    force-out();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sin), size-of(<sockaddr-in>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end
end method;

define method bind
    (sock-fd :: <integer>, ipv6 :: <ipv6-socket-address>) => ()
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    sin6.sin6-family := $af-inet6;
    sin6.sin6-port := c-htons(ipv6.socket-address-port);
    inet-pton(ipv6, sin6.sin6-addr*);
    format-out("bind(%d, %s:%d)\n", sock-fd, inet-ntop($af-inet6, sin6.sin6-addr*), c-ntohs(sin6.sin6-port));
    format-out("  address_len: %d (%d)\n", size-of(<sockaddr-in6>), size-of(<sockaddr-in6*>));
    force-out();
    if (-1 == c-bind(sock-fd, pointer-cast(<sockaddr*>, sin6), size-of(<sockaddr-in6>)))
      unix-socket-error(<socket-error>, "bind");
    end;
  end;
end method;

define function accept
    (sock-fd :: <integer>) => (peer-fd :: <integer>, peer-address :: <socket-address>)
  // We pass a sockaddr_in6* to accept() with the idea that it has enough space for
  // either an IPv4 or v6 address. Then cast to sockaddr_in* if needed.
  with-stack-structure (peer-addr :: <sockaddr*>)
    clear-memory!(peer-addr, size-of(<sockaddr>));
    with-stack-structure (peer-addr-size :: <c-int*>)
      pointer-value(peer-addr-size) := size-of(<sockaddr>);
      format-out("calling accept on %d\n", sock-fd);
      force-out();
      let peer-fd = c-accept(sock-fd, peer-addr, peer-addr-size);
      if (peer-fd == -1)
        unix-socket-error(<socket-error>, "accept");
      end;
      let socket-address
        = select (peer-addr.sa-family)
            $af-inet => sockaddr-to-ipv4-address(pointer-cast(<sockaddr-in*>, peer-addr));
            $af-inet6 => sockaddr-to-ipv6-address(pointer-cast(<sockaddr-in6*>, peer-addr));
            otherwise =>
              socket-error("unexpected address family (%d) in peer address returned"
                             " by accept", peer-addr.sa-family);
          end;
      values(peer-fd, socket-address)
    end
  end
end function;

define function recv
    (sock-fd :: <integer>, buffer :: <bytes>, #key flags :: <integer> = 0)
 => (nbytes :: <integer>)
  let nbytes = c-recv(sock-fd, buffer, buffer.size, flags);
  if (nbytes == -1)
    unix-socket-error(<socket-error>, "recv");
  else
    nbytes
  end
end function;

define function send
    (sock-fd :: <integer>, buffer :: <bytes>,
     #key flags :: <integer> = 0,
          end: epos :: <integer> = buffer.size)
 => (nbytes :: <integer>)       // -1 = error
  let nbytes = c-send(sock-fd, buffer, epos, flags);
  if (nbytes == -1)
    unix-socket-error(<socket-error>, "send");
  else
    nbytes
  end
end function;

define generic connect (sock-fd :: <integer>, addr :: <socket-address>) => ();

define method connect (sock-fd :: <integer>, ipv4 :: <ipv4-socket-address>) => ()
  with-stack-structure (sin :: <sockaddr-in*>)
    sin.sin-family := $af-inet;
    sin.sin-port := c-htons(ipv4.socket-address-port);
    inet-pton(ipv4, pointer-cast(<c-char*>, sin.sin-addr*));
    if (-1 == c-connect(sock-fd, sin, size-of(<sockaddr-in>)))
      unix-socket-error(<socket-error>, "connect");
    end;
  end;
end method;

define method connect (sock-fd :: <integer>, ipv6 :: <ipv6-socket-address>) => ()
  with-stack-structure (sin6 :: <sockaddr-in6*>)
    sin6.sin6-family := $af-inet6;
    sin6.sin6-port := c-htons(ipv6.socket-address-port);
    inet-pton(ipv6, sin6.sin6-addr*);
    if (-1 == c-connect(sock-fd, sin6, size-of(<sockaddr-in6>)))
      unix-socket-error(<socket-error>, "connect");
    end;
  end;
end method;
