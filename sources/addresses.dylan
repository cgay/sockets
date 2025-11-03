Module: sockets-impl


define generic socket-address-ip-address (addr :: <socket-address>) => (addr :: <string>);
define generic socket-address-port       (addr :: <socket-address>) => (port :: <integer>);
define generic socket-address-host       (addr :: <socket-address>) => (name :: <string>);
define generic socket-address-string     (addr :: <socket-address>, #key numeric?)
  => (addr&port :: <string>);

// A socket address has enough information to connect to a service, namely an IP address
// and a port number. It also tracks the host name when requested to do so, but is
// careful not to proactively try to resolve the host name via DNS unless requested.
// Either the IP address or host name must be supplied at initialization time.
define abstract class <socket-address> (<object>)
  constant slot socket-address-ip-address :: <string>,
    init-keyword: ip-address:;
  constant slot socket-address-port :: <integer>,
    required-init-keyword: port:;
  slot %host :: false-or(<string>) = #f,
    init-keyword: host:;
end class;

define method make
    (class == <socket-address>,
     // TODO: this is dumb. just use host and drop ip-address
     #rest initargs, #key host :: false-or(<string>), ip-address :: false-or(<string>))
 => (addr :: <socket-address>)
  if (~ip-address & ~host)
    socket-error("either host: or ip-address: (or both) must be supplied when"
                   " creating a <socket-address>");
  end;
  if (host & ~ip-address)
    ip-address := first(resolve-host(host));
  end;
  let class = iff(member?(':', ip-address),
                  <ipv6-socket-address>,
                  <ipv4-socket-address>);
  apply(next-method, class, ip-address: ip-address, initargs)
end method;

define method as
    (class == <string>, addr :: <socket-address>) => (presentation-address :: <string>)
  socket-address-string(addr)
end method;

define class <ipv4-socket-address> (<socket-address>) end;

define method socket-address-string
    (addr :: <ipv4-socket-address>, #key numeric? :: <boolean>) => (addr&port :: <string>)
  let host = addr.%host;
  concatenate(iff(numeric? | ~host,
                  addr.socket-address-ip-address,
                  host),
              ":",
              integer-to-string(addr.socket-address-port))
end method;

define method print-object
    (addr :: <socket-address>, stream :: <stream>) => ()
  printing-object (addr, stream)
    print(addr.socket-address-string, stream);
  end;
end method;

define class <ipv6-socket-address> (<socket-address>)
  // TODO: support zones [::1]:443%3 or [::1]:443%eth0
end class;

define method socket-address-string
    (addr :: <ipv6-socket-address>, #key numeric? :: <boolean>) => (addr&port :: <string>)
  let host = addr.%host;
  concatenate("[",
              iff(numeric? | ~host,
                  addr.socket-address-ip-address,
                  host),
              "]:",
              integer-to-string(addr.socket-address-port))
end method;
