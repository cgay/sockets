Module: sockets-impl


define generic host-port-string (addr :: <socket-address>) => (string :: <string>);
define generic address-string   (addr :: <socket-address>) => (string :: <string>);
define generic address-port     (addr :: <ip-address>)     => (port   :: <uint>);
define generic address-zone     (addr :: <ipv6-address>)   => (zone   :: false-or(<string>));
define generic address-path     (addr :: <unix-address>)   => (path   :: <string>);
define generic host-name        (host :: <host-address>)   => (name   :: <string>);
define generic host-addresses   (host :: <host-address>)   => (addrs  :: <sequence>);

define generic resolve-host-name    (name :: <string>)     => (addrs  :: <sequence>);
define generic resolve-host-address (addr :: <ip-address>) => (names  :: <sequence>);

define abstract class <socket-address> (<object>)
  // Whatever uniquely identifies this socket address. For IP addrs this is the
  // presentation address string; for UNIX it is the file path.
  constant slot address-string :: <string>, required-init-keyword: string:;
end class;

define abstract class <ip-address> (<socket-address>)
  constant slot address-port :: <uint>, required-init-keyword: port:;
end class;

define class <ipv4-address> (<ip-address>) end;

define class <ipv6-address> (<ip-address>)
  constant slot address-zone :: false-or(<string>) = #f, init-keyword: zone:;
end class;

// Holds all known addresses for a host and when establishing connections those addresses
// are tried in turn until one works.
define class <host-address> (<ip-address>)
  slot host-addresses :: <sequence> = #[];
end class;

// TODO: unignore
ignore(host-addresses, host-addresses-setter);

define method host-name (addr :: <host-address>) => (name :: <string>)
  addr.address-string
end method;

define class <unix-address> (<socket-address>) end;

define method address-path (addr :: <unix-address>) => (path :: <string>)
  addr.address-string
end method;

// --------------------------------------------------------------------------------
// Address instantiation

define method make
    (class == <socket-address>, #rest initargs, #key string :: <string>)
 => (addr :: <socket-address>)
  apply(next-method,
        case
          member?(':', string) => <ipv6-address>;
          member?('/', string) | member?('\\', string)   => <unix-address>;
          every?(rcurry(member?, "0123456789."), string) => <ipv4-address>;
          otherwise => <host-address>;
        end,
        initargs)
end method;

define method make
    (class == <ip-address>, #rest initargs, #key) => (addr :: <ip-address>)
  apply(next-method, <socket-address>, initargs)
end method;

// --------------------------------------------------------------------------------
// Address printing

define method as
    (class == <string>, addr :: <socket-address>) => (presentation-address :: <string>)
  addr.address-string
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
    (addr :: <ipv4-address>) => (string :: <string>)
  concatenate(addr.address-string, ":", addr.address-port.integer-to-string)
end method;

define method host-port-string
    (addr :: <ipv6-address>) => (string :: <string>)
  let zone = addr.address-zone;
  let z = iff(zone, concatenate("%", zone), "");
  concatenate("[", addr.address-string, z, "]:", addr.address-port.integer-to-string)
end method;

define method host-port-string
    (addr :: <host-address>) => (string :: <string>)
  concatenate(addr.host-name, ":", addr.address-port.integer-to-string)
end method;

define method host-port-string
    (addr :: <unix-address>) => (string :: <string>)
  concatenate("[", addr.address-path, "]") // there is no port
end method;
