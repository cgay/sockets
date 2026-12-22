Module: sockets-impl
Synopsis: Sockets for communicating between processes on one machine via a file name


// Unix domain (AF_UNIX) sockets. There are two pairs of classes, analogous to the TCP and
// UDP classes:
//
//   <unix-server-socket>, <unix-client-socket> - Connections that carry a stream of
//       bytes, like TCP.
//   <unix-datagram-server-socket>, <unix-datagram-client-socket> - Datagrams, like UDP
//       except that they are reliable and arrive in order.
//
// The address: is a <unix-address>, a <file-locator>, or a string. A string is always
// taken to be a pathname, even if it doesn't contain a slash. There is no port.
//
// Binding a socket to a pathname creates a file, which the OS does not delete when the
// socket is closed, and binding to a name that exists fails. So:
//
// * `close` deletes the file, if it is still the one that the socket created.
//
// * If the program was killed it had no chance to do that. Pass `remove-stale-file?: #t`
//   to delete a file left behind that way: if the name is in use by a socket file that no
//   socket is bound to any more, the file is deleted and binding is tried again. A file
//   that is not a socket, or that is in use, is not deleted, and <address-in-use-error> is
//   signalled as usual. The default is #f because checking and deleting isn't atomic: if
//   two servers start at the same moment one could delete the other's new file.
//
// Unlike the TCP and UDP classes these are concrete classes, since their implementation
// is entirely in terms of functions that a Windows back-end would have to provide anyway.

define abstract class <unix-socket> (<socket>)
  // The address whose file this socket created, and the file's identity, or #f if the
  // socket hasn't created a file.
  slot %bound-address :: false-or(<unix-address>) = #f;
  slot %bound-file-id :: false-or(<integer>) = #f;
end class;

define method make
    (class :: subclass(<unix-socket>), #rest initargs, #key address)
 => (sock :: <unix-socket>)
  apply(next-method, class,
        address: ensure-unix-address(address),
        initargs)
end method;

define method ensure-unix-address
    (addr :: <unix-address>) => (addr :: <unix-address>)
  addr
end method;

define method ensure-unix-address
    (path :: type-union(<string>, <file-locator>)) => (addr :: <unix-address>)
  as(<unix-address>, path)
end method;

define method ensure-unix-address (addr :: <object>) => (addr :: <unix-address>)
  socket-error("%= is not a valid address for a unix domain socket", addr)
end method;

define method close (sock :: <unix-socket>, #key abort? :: <boolean>) => ()
  let addr = sock.%bound-address;
  let id = sock.%bound-file-id;
  sock.%bound-address := #f;
  sock.%bound-file-id := #f;
  block ()
    // Delete the file before closing the descriptor. After closing it, the OS could give
    // the file's identity to a file that another process creates.
    if (addr & id)
      remove-socket-file(addr, id);
    end;
  cleanup
    next-method();
  end;
end method;

// Create sock's descriptor, unless it already has one.
define function open-unix-descriptor
    (sock :: <unix-socket>, socket-type :: <integer>) => ()
  unless (sock.%descriptor)
    sock.%descriptor := socket($af-unix, socket-type, $af-unspec);
  end;
  descriptor-nonblocking?(sock.%descriptor) := #t;
end function;

// Bind sock to `addr`, and remember which file that created so that `close` can delete it.
define function bind-unix-socket
    (sock :: <unix-socket>, addr :: <unix-address>, remove-stale-file? :: <boolean>)
 => ()
  let fd = sock.%descriptor;
  block ()
    bind(fd, addr, #f);
  exception (err :: <address-in-use-error>,
             test: method (err)
                     remove-stale-file? & remove-stale-socket-file(addr)
                   end)
    bind(fd, addr, #f);
  end;
  sock.%bound-address := addr;
  sock.%bound-file-id := socket-file-id(addr);
end function;

// If `addr` names a socket file that no socket is bound to any more, delete it. Returns
// true if the file was deleted.
//
// To find out, try to connect to it with both types of socket. If no socket is bound to the
// file both are refused. If one is, connecting with the wrong type of socket fails with
// EPROTOTYPE instead. Trying only the right type wouldn't do, because ECONNREFUSED could
// also mean that a server isn't listening yet or, on macOS, that its listen queue is full.
define function remove-stale-socket-file
    (addr :: <unix-address>) => (removed? :: <boolean>)
  let id = socket-file-id(addr);
  if (id)
    // Try datagram first so that a running stream server doesn't see a connection.
    connection-refused?(addr, $sock-dgram)
      & connection-refused?(addr, $sock-stream)
      & remove-socket-file(addr, id)
  end
end function;

define function connection-refused?
    (addr :: <unix-address>, socket-type :: <integer>) => (refused? :: <boolean>)
  let fd = socket($af-unix, socket-type, $af-unspec);
  block ()
    connect(fd, addr, #f, timeout: 0);
    #f
  cleanup
    c-close(fd);
  exception (<connection-refused-error>)
    #t
  exception (<socket-error>)
    // For example, EPROTOTYPE, a timeout because the server is busy, or no permission.
    #f
  end
end function;

// Return a number that identifies the socket file named by `addr`, or #f if there isn't
// one or it's some other kind of file.
define function socket-file-id (addr :: <unix-address>) => (id :: false-or(<integer>))
  if (~addr.abstract-address?)
    let id = with-c-string (path = addr.address-string)
               c-socket-file-id(path)
             end;
    id >= 0 & id
  end
end function;

// Delete the socket file named by `addr` if it still has the given id. Returns true if
// the file was deleted.
define function remove-socket-file
    (addr :: <unix-address>, id :: <integer>) => (removed? :: <boolean>)
  let status = with-c-string (path = addr.address-string)
                 c-remove-socket-file(path, id)
               end;
  status == 0
end function;

// --------------------------------------------------------------------------------
// Stream sockets

define class <unix-server-socket> (<unix-socket>, <server-socket>) end;

define method initialize
    (sock :: <unix-server-socket>,
     #key backlog :: <uint> = $somaxconn, remove-stale-file? :: <boolean>)
 => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    next-method();
    open-unix-descriptor(sock, $sock-stream);
    bind-unix-socket(sock, sock.socket-address, remove-stale-file?);
    listen(sock.%descriptor, backlog: backlog);
  end;
end method;

define method client-socket-class
    (sock :: <unix-server-socket>) => (class == <unix-client-socket>)
  <unix-client-socket>
end method;

// The peer address is usually unnamed (its address-string is "") because clients rarely
// bind their sockets to a pathname. The peer port is always 0.
define method accept
    (sock :: <unix-server-socket>, #key timeout :: <timeout> = sock.socket-timeout)
 => (sock :: <unix-client-socket>, peer-addr :: <unix-address>, peer-port :: <port>)
  let (peer-sd, peer-addr, peer-port)
    = posix-accept(socket-descriptor(sock), timeout: timeout);
  values(make(client-socket-class(sock), descriptor: peer-sd, address: peer-addr),
         peer-addr,
         peer-port)
end method;

define class <unix-client-socket> (<unix-socket>, <client-socket>) end;

define method initialize
    (sock :: <unix-client-socket>, #key descriptor) => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    next-method();
    open-unix-descriptor(sock, $sock-stream);
    // If a descriptor was provided (e.g., by `accept`) the socket is already connected.
    if (~descriptor)
      connect(sock.%descriptor, sock.socket-address, #f, timeout: sock.socket-timeout);
    end;
  end;
end method;

// --------------------------------------------------------------------------------
// Datagram sockets

define class <unix-datagram-server-socket> (<unix-socket>, <server-socket>) end;

define method initialize
    (sock :: <unix-datagram-server-socket>, #key remove-stale-file? :: <boolean>) => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    next-method();
    open-unix-descriptor(sock, $sock-dgram);
    bind-unix-socket(sock, sock.socket-address, remove-stale-file?);
  end;
end method;

define method client-socket-class
    (sock :: <unix-datagram-server-socket>) => (class == <unix-datagram-client-socket>)
  <unix-datagram-client-socket>
end method;

// Receive one datagram, as for <udp-server-socket>. To reply, pass the peer address to
// `send-bytes`. If the client didn't give its socket a local address, the peer address is
// unnamed (its address-string is "") and there is no way to reply.
define method receive-bytes
    (sock :: <unix-datagram-server-socket>,
     #key count :: <uint?>, buffer, timeout :: <timeout> = sock.socket-timeout)
 => (nbytes :: <uint>, peer-addr :: <unix-address>, peer-port :: <port>)
  receive-datagram(sock, count, buffer, timeout)
end method;

// Unlike a UDP client, which the OS gives a port, a client that needs to receive replies
// must have its own pathname, `local-address:`. It must be different for each client. The
// remove-stale-file?: argument applies to it.
define class <unix-datagram-client-socket> (<unix-socket>, <client-socket>) end;

define method initialize
    (sock :: <unix-datagram-client-socket>,
     #key local-address, remove-stale-file? :: <boolean>)
 => ()
  // Close the descriptor if anything below fails.
  closing-socket-on-failure (sock)
    next-method();
    open-unix-descriptor(sock, $sock-dgram);
    if (local-address)
      bind-unix-socket(sock, ensure-unix-address(local-address), remove-stale-file?);
    end;
    // This only records the peer address, so it doesn't wait.
    connect(sock.%descriptor, sock.socket-address, #f);
  end;
end method;
