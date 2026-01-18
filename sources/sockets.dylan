Module: sockets-impl
Synopsis: Platform-independent sockets APIs


define generic socket-address    (sock :: <socket>)    => (address :: <socket-address>);
define generic socket-descriptor (sock :: <socket>)    => (desc :: <uint?>);
define generic socket-port (sock :: <ip-socket-mixin>) => (port :: <port>);

// Given a socket class return the platform-specific implementation class.
define generic platform-socket-class
    (abstract-class :: subclass(<socket>))
 => (concrete-class :: <class>);

define generic client-socket-class
    (sock :: <server-socket>)
 => (class :: subclass(<client-socket>));

define open abstract class <socket> (<closable-object>)
  // The socket descriptor is usually #f until the `initialize` method has finished
  // executing.
  slot socket-descriptor :: <uint?> = #f,
    init-keyword: descriptor:;
  constant slot socket-address :: <socket-address>,
    required-init-keyword: address:;
  constant slot socket-input-buffer :: <socket-buffer> = make(<byte-buffer>),
    init-keyword: input-buffer:;
end class;

define method make
    (class :: subclass(<socket>), #rest initargs, #key address) => (sock :: <socket>)
  apply(next-method, class,
        address: as(<socket-address>, address), // convert strings
        initargs)
end method;

define abstract class <ip-socket-mixin> (<object>)
  slot socket-port :: <port>, required-init-keyword: port:;
end class;

define method initialize
    (sock :: <ip-socket-mixin>, #key address :: <socket-address>, port :: <port> = 0)
 => ()
  next-method();
  if (port == 0)
    let (_, port) = host-and-port(sock);
    sock.socket-port := port;
  end;
end method;

// Not to be confused with a socket descriptor, which is the <uint> in the union below.
define constant <socket-designator>
  = type-union(<socket>, <uint>);

// Client sockets are for initiating a connection to a service and also are returned from
// calls to `accept`. (We'll see if a separate <peer-socket> is useful for the latter.)
define abstract class <client-socket> (<socket>)
end class;

define abstract class <server-socket> (<socket>)
end class;

define generic accept
    (sock :: <server-socket>, #key)
 => (sock :: <client-socket>, peer-addr :: <socket-address>, peer-port :: <port>);

// Send `bytes` between indices `start` and `end` to the socket.  If `address` and `port`
// are provided (e.g. for UDP) then the `sendto` system call is used instead of `send`.
// Signals an instance of `<socket-error>` if a system call fails.
define open generic send-bytes
    (sock :: <socket-designator>, bytes :: <bytes>, #key start, end: epos, address, port)
 => ();

define method send-bytes
    (sock :: <socket>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size, address, port)
 => ()
  send-bytes(sock.socket-descriptor, bytes,
             start: start, end: epos, address: address, port: port)
end method;

// Read data available on the socket into `socket`s buffer.  On exit, the socket's input
// buffer will contain (additional) new data unless end-of-input is encountered without
// having read any bytes. (For example, the previous call read all the data and the
// connection was closed.)
//
// If `count` is false `receive-bytes` returns after the first request to the OS for more
// data, otherwise requests are made until `count` bytes have been received or the socket
// is closed.
//
// Signals an instance of `<socket-error>` if a system call fails.
define open generic receive-bytes
    (sock :: <socket>, #key count)
 => (nbytes :: <uint>, peer-address :: <socket-address?>, peer-port :: <port?>);

define enum-class <eol-rule> (<object>)
  $crlf-only();
  $lf-only();
  $crlf-or-lf();
end;
ignore($eol-rule-instances);

define open generic receive-line
    (sock :: <socket>, #key eol-rule)
 => (line :: <string>, newline? :: <boolean>);

// Read data into sock's input buffer until a full line is found.  Returns two values:
//   line - A newly allocated string containing the line excluding the final LF or CRLF.
//   newline? - #t if the line terminated with an end-of-line sequence or #f if
//       end-of-input was encountered (ex: due to the connection closing)
// On exit the socket's input buffer may contain data that was received after the
// returned line.
define method receive-line
    (sock :: <socket>, #key eol-rule :: <eol-rule> = $crlf-or-lf)
 => (line :: <string>, newline? :: <boolean>)
  let crlf-ok? = eol-rule ~== $lf-only;
  let buf :: <byte-char-buffer> = sock.socket-input-buffer; // can err if wrong type
  iterate loop (dbg-i = 0)
    let data :: <byte-string> = buf.buffer-data;
    let bpos :: <uint> = buf.buffer-bpos;
    let epos :: <uint> = buf.buffer-epos;
    let len :: <integer> = epos - bpos;
    let newline-pos = position(data, '\n', start: bpos, end: epos);
    // format-out("(%d) bpos: %=, epos: %=, len: %=, newline-pos: %=\n",
    //            dbg-i, bpos, epos, len, newline-pos);
    // force-out();
    local
      method make-line (eol-start, nl-pos)
        // TODO: make API that doesn't create a copy but instead returns the bounds of
        // the line in the current buffer.  More error-prone but more efficient.
        let line = make(<byte-string>, size: eol-start - bpos);
        copy-bytes(line, 0, data, bpos, eol-start - bpos);
        buf.buffer-bpos := nl-pos + 1;
        line
      end method;
    if (newline-pos)
      let eol = newline-pos;
      if (crlf-ok?
            & eol - 1 >= bpos
            & data[eol - 1] == '\r')
        values(make-line(eol - 1, newline-pos), #t)
      elseif (eol-rule == $crlf-only)
        loop(dbg-i + 1)
      else
        values(make-line(eol, eol), #t)
      end
    elseif (buf.size - epos == 0)
      buffer-ensure-space(buf);
      loop(dbg-i + 1)
    else
      // Read more data into buffer and check again for newline.
      let n = receive-bytes(sock /* TODO: , start: epos */);
      // format-out("  receive-bytes => %d\n", n); force-out();
      if (n == 0)
        values(make-line(epos, epos), #f)
      else
        loop(dbg-i + 1)
      end
    end
  end iterate;
end method receive-line;

/*
define method peek-byte
    (sock :: <tcp-client-socket>) => (byte :: false-or(<integer>))
  let buf :: <socket-buffer> = sock.socket-input-buffer;
  let bpos :: <uint> = buf.buffer-bpos;
  let epos :: <uint> = buf.buffer-epos;
  let data :: <vector> = buf.buffer-data;
  if (bpos < epos)
    as(<integer>, data[bpos])   // not empty \o/
  else
    if (epos == data.size)
      buffer-ensure-space(buf);
      data := buf.buffer-data;
      bpos := buf.buffer-bpos;
    end;
    if (receive-bytes(sock) > 0)
      as(<integer>, data[bpos])
    end
  end
end method;
*/

define generic socket-option
    (sock :: <socket-designator>, option :: <socket-option>)
 => (value);

define generic socket-option-setter
    (new-value, sock :: <socket-designator>, option :: <socket-option>)
 => (new-value);

define method socket-option
    (sock :: <socket>, option :: <socket-option>) => (value)
  socket-option(sock.socket-descriptor, option)
end method;

define method socket-option-setter
    (new-value, sock :: <socket>, option :: <socket-option>)
 => (new-value)
  socket-option(sock.socket-descriptor, option) := new-value
end method;
