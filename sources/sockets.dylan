Module: sockets-impl
Synopsis: Platform-independent sockets APIs


define generic socket-address    (sock :: <socket>) => (address :: <socket-address>);
define generic socket-descriptor (sock :: <socket>) => (desc :: <uint>);


// Platform-specific files implement this method for <tcp-client-socket>,
// <tcp-server-socket>, <udp-client-socket>, and <udp-server-socket>.
define generic platform-socket-class
    (abstract-class :: subclass(<socket>))
 => (concrete-class :: <class>);

define generic client-socket-class
    (sock :: <server-socket>)
 => (class :: subclass(<client-socket>));

define open abstract class <socket> (<object>)
  // Both Unix and Winsock2 use integer socket descriptors so we'll consider this
  // universal to all sockets.
  constant slot socket-descriptor :: <uint>,
    required-init-keyword: descriptor:;
  constant slot socket-address :: <socket-address>,
    required-init-keyword: address:;

  slot %read-buffer :: <bytes> = "";
end class;

// TODO: The only reason we distinguish client and server sockets is to limit which
// functions apply to them. If we didn't do that you could call `accept` on a "client
// socket". What would that mean?  Would you just get a nice error? Maybe it's worth
// simplifying the class hierarchy.

// Client sockets are for initiating a connection to a service and also are returned from
// calls to `accept`. (We'll see if a separate <peer-socket> is useful for the latter.)
define abstract class <client-socket> (<socket>)
end class;

define abstract class <server-socket> (<socket>)
end class;

define generic accept
    (sock :: <server-socket>, #key)
 => (sock :: <client-socket>, peer-addr :: <socket-address>);

// Part of the "mid-level API", write bytes directly to the socket without using streams.
define generic write-bytes
    (sock :: <socket>, bytes :: <bytes>, #key start, end: _end)
 => ();

define constant $default-read-buffer-size :: <uint> = 16384;

define method socket-read-buffer
    (sock :: <socket>) => (buffer :: <bytes>)
  if (sock.%read-buffer = "")
    sock.%read-buffer := make(<byte-vector>, size: $default-read-buffer-size);
  else
    sock.%read-buffer
  end
end method;

// Read bytes into either the provided <bytes> `buffer` or a newly allocated buffer.  If
// `start` and/or `end` are provided they limit the part of the buffer that is used. If
// `fill-buffer?` is true, data is read into `buffer` until it is full or the connection
// is closed.  With the default values a newly allocated buffer is returned with whatever
// data was available, up to the size of the implementation's default buffers, which is
// unspecified.  Callers should never modify the returned buffer unless they explicitly
// allocated it.
define generic read-bytes
    (sock :: <socket>, #key buffer, start, end: _end, fill-buffer?)
 => (bytes :: <bytes>, nbytes :: <uint>);

define method read-bytes
    (sock :: <socket>,
     #key buffer :: false-or(<bytes>),
          start: bpos :: <uint> = 0, end: epos :: <uint?>,
          fill-buffer? :: <boolean>)
 => (bytes :: <bytes>, nbytes :: <uint>)
  let buffer = buffer | sock.socket-read-buffer;
  let epos = epos | buffer.size;
  let length = epos - bpos;
  if (epos > buffer.size)
    socket-error("read-bytes buffer (%d bytes) is too small for start: %d, end: %d",
                 buffer.size, bpos, epos);
  end;
  %read-bytes(sock.socket-descriptor, buffer, bpos, epos)
end method;
