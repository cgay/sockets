Module: sockets-impl


define generic address-string    (addr :: <socket-address>) => (string :: <string>);
define generic address-zone      (addr :: <ipv6-address>)   => (zone   :: false-or(<string>));
define generic host-name         (host :: <host>)           => (name   :: <string>);
define generic host-addresses    (host :: <host>)           => (addrs  :: <sequence>);
define generic wildcard-address? (addr :: <socket-address>) => (wildcard? :: <boolean>);

define generic address-equal?
    (a1 :: <socket-address>, a2 :: <socket-address>) => (equal? :: <boolean>);

// Lookup a host name and return a sequence of its <socket-address>es.
define generic resolve-host (name :: <string>) => (addresses :: <sequence>);

define abstract class <socket-address> (<object>)
  // The presentation address: e.g., "127.0.0.1", "::1", a host name, or a unix socket
  // pathname.
  constant slot address-string :: <string>, required-init-keyword: string:;
end class;

define constant <socket-address?> = false-or(<socket-address>);

define abstract class <ip-address> (<socket-address>) end;

define class <ipv4-address> (<ip-address>) end;

// The zone says which network interface a link-local address belongs to. It is either the
// name of an interface or its number, in decimal.
define class <ipv6-address> (<ip-address>)
  constant slot address-zone :: false-or(<string>) = #f, init-keyword: zone:;
end class;

// Accept a zone in the string, as in "fe80::1%eth0", and move it to the address-zone slot.
define method make
    (class == <ipv6-address>, #rest initargs, #key string :: <string>, zone)
 => (addr :: <ipv6-address>)
  let percent = position(string, '%');
  if (percent)
    let string-zone = copy-sequence(string, start: percent + 1);
    if (string-zone.empty? | (zone & zone ~= string-zone))
      error(make(<invalid-ip-address>,
                 format-string: "%= has an empty zone or doesn't match the zone %=",
                 format-arguments: list(string, zone)));
    end;
    next-method(class, string: copy-sequence(string, end: percent), zone: string-zone)
  else
    next-method()
  end
end method;

// The host name is stored in the inherited address-string slot.
define class <host> (<socket-address>)
  constant slot host-addresses :: <sequence>, // of <socket-address>
    required-init-keyword: addresses:;
end class;

define method make
    (class == <host>, #rest initargs, #key name, string, addresses)
 => (host :: <host>)
  // Accept name: as a synonym for string:.
  let name = name | string | socket-error("a name: argument is required");
  let addrs = addresses | resolve-host(name);
  if (addrs.empty?)
    socket-error("host %= has no addresses", name);
  end;
  // Convert strings to socket addresses if necessary.
  apply(next-method, class,
        string: name,
        addresses: map(curry(as, <socket-address>), addrs),
        initargs)
end method;

define inline method host-name (host :: <host>) => (name :: <string>)
  host.address-string
end method;

// Return the address to use when only one can be used. For a <host> this is its first
// address; make(<host>) guarantees there is at least one.
//
// Client sockets try all of a host's addresses; see concrete-addresses. Server sockets
// don't, because if the first address is in use a server should find out, rather than
// listen where its clients might not look.
define generic concrete-address
    (addr :: <socket-address>) => (addr :: <socket-address>);

define method concrete-address (addr :: <socket-address>) => (addr :: <socket-address>)
  addr
end method;

define method concrete-address (host :: <host>) => (addr :: <socket-address>)
  host.host-addresses[0]
end method;

// Return all the addresses to try, in order, when connecting to `addr`.
define generic concrete-addresses
    (addr :: <socket-address>) => (addrs :: <sequence>);

define method concrete-addresses (addr :: <socket-address>) => (addrs :: <sequence>)
  list(addr)
end method;

define method concrete-addresses (host :: <host>) => (addrs :: <sequence>)
  host.host-addresses
end method;

// The Windows implementation will support this too, so it is oddly not UNIX specific.
// The socket pathname is stored in the inherited address-string slot. It is "" for the
// address of a socket that isn't bound to a pathname, which is normal for the client end of
// a connection. On Linux it may also be an "abstract" address, which starts with a NUL
// character and doesn't refer to a file.
define class <unix-address> (<socket-address>) end;

define function abstract-path? (path :: <string>) => (abstract? :: <boolean>)
  ~path.empty? & path[0] == '\0'
end function;

define function abstract-address? (addr :: <unix-address>) => (abstract? :: <boolean>)
  abstract-path?(addr.address-string)
end function;

// --------------------------------------------------------------------------------
// Address instantiation

define method make
    (class == <socket-address>, #rest initargs, #key string :: <string>)
 => (addr :: <socket-address>)
  case
    member?(':', string) =>
      apply(make, <ipv6-address>, initargs);
    member?('/', string) | member?('\\', string) =>
      apply(make, <unix-address>, initargs);
    every?(rcurry(member?, "0123456789."), string) =>
      apply(make, <ipv4-address>, initargs);
    otherwise =>
      // Let make(<host>) resolve the name. (Passing addresses: list(string) here
      // caused infinite recursion because each address string was converted back
      // to a <host> via as(<socket-address>, string).)
      apply(make, <host>, initargs);
  end
end method;

define method make
    (class == <ip-address>, #rest initargs, #key string :: <string>)
 => (addr :: <ip-address>)
  apply(make,
        case
          member?(':', string) =>
            <ipv6-address>;
          every?(rcurry(member?, "0123456789."), string) =>
            <ipv4-address>;
          otherwise =>
            error(make(<invalid-ip-address>,
                       format-string: "%= is not a valid IPv4 or IPv6 address",
                       format-arguments: list(string)));
        end,
        initargs)
end method;

define method as
    (class :: subclass(<socket-address>), string :: <string>)
 => (addr :: <socket-address>)
  make(class, string: string)
end method;

define method as
    (class == <unix-address>, file :: <file-locator>) => (addr :: <unix-address>)
  make(class, string: as(<string>, file))
end method;

// --------------------------------------------------------------------------------
// Address printing

define method as
    (class == <string>, addr :: <socket-address>) => (presentation-address :: <string>)
  addr.address-string
end method;

// Include the zone so that the result can be converted back to the same address.
define method as
    (class == <string>, addr :: <ipv6-address>) => (presentation-address :: <string>)
  let zone = addr.address-zone;
  iff(zone,
      concatenate(addr.address-string, "%", zone),
      addr.address-string)
end method;

define method print-object
    (addr :: <socket-address>, stream :: <stream>) => ()
  printing-object (addr, stream)
    print(addr.address-string, stream, escape?: #f);
  end;
end method;

define method print-object
    (addr :: <ipv6-address>, stream :: <stream>) => ()
  printing-object (addr, stream)
    print(addr.address-string, stream);
    let zone = addr.address-zone;
    if (zone)
      print("%", stream, escape?: #f);
      print(zone, stream, escape?: #f);
    end;
  end;
end method;

define method host-port-string
    (sock :: <socket>, port :: <port>) => (string :: <string>)
  host-port-string(sock.socket-address, port)
end method;

define method host-port-string
    (addr :: <ipv4-address>, port :: <port>) => (string :: <string>)
  concatenate(addr.address-string, ":", port.integer-to-string)
end method;

define method host-port-string
    (addr :: <ipv6-address>, port :: <port>) => (string :: <string>)
  concatenate("[", as(<string>, addr), "]:", port.integer-to-string)
end method;

define method host-port-string
    (addr :: <host>, port :: <port>) => (string :: <string>)
  concatenate(addr.host-name, ":", port.integer-to-string)
end method;

define method host-port-string
    (addr :: <unix-address>, port :: <port>) => (string :: <string>)
  // There is no port.
  let path = addr.address-string;
  case
    path.empty?         => "[unnamed]";
    // This is how Linux tools such as ss display abstract addresses.
    abstract-path?(path) => concatenate("[@", copy-sequence(path, start: 1), "]");
    otherwise           => concatenate("[", path, "]");
  end
end method;

// --------------------------------------------------------------------------------
// Address utilities

// Return the bytes of an IP address in network order (4 for IPv4 or 16 for IPv6), or #f if
// its string isn't a valid address. The same IPv6 address can be written in many ways, so
// compare these rather than the strings.
define generic address-bytes
    (addr :: <ip-address>) => (bytes :: false-or(<byte-vector>));

// I'm not a big believer in writing new methods on `=` because it can be difficult to
// track down callers and make the calling code less clear.

define method address-equal?
    (a1 :: <socket-address>, a2 :: <socket-address>) => (equal? == #f)
  #f
end method;

define method address-equal?
    (a1 :: <ipv4-address>, a2 :: <ipv4-address>) => (equal? :: <boolean>)
  a1.address-string = a2.address-string
end method;

define method address-equal?
    (a1 :: <ipv6-address>, a2 :: <ipv6-address>) => (equal? :: <boolean>)
  (a1.address-zone = a2.address-zone)
    & (a1.address-string = a2.address-string
         | begin
             let bytes1 = a1.address-bytes;
             let bytes2 = a2.address-bytes;
             bytes1 & bytes2 & bytes1 = bytes2
           end)
end method;

define method address-equal?
    (a1 :: <host>, a2 :: <host>) => (equal? :: <boolean>)
  (a1.host-name = a2.host-name)
    & begin
        let a1-addrs = a1.host-addresses;
        let a2-addrs = a2.host-addresses;
        local method subset? (addrs1, addrs2)
                every?(rcurry(member?, addrs2, test: address-equal?), addrs1)
              end;
        subset?(a1-addrs, a2-addrs) & subset?(a2-addrs, a1-addrs)
      end
end method;

define method address-equal?
    (a1 :: <unix-address>, a2 :: <unix-address>) => (equal? :: <boolean>)
  let equal? = iff($os-name == #"win32",
                   string-equal-ic?,
                   \=);
  equal?(a1.address-string, a2.address-string)
end method;

define method wildcard-address? (addr :: <socket-address>) => (wild? == #f)
  #f
end method;

define method wildcard-address? (addr :: <ip-address>) => (wild? :: <boolean>)
  let bytes = addr.address-bytes;
  bytes & every?(zero?, bytes)
end method;
