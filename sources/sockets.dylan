Module: sockets-impl
Synopsis: Platform-independent sockets APIs


define generic socket-address    (sock :: <socket>)    => (address :: <socket-address>);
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
  // executing, and is #f again after the socket is closed. Use `socket-descriptor` to
  // access it.
  slot %descriptor :: <uint?> = #f,
    init-keyword: descriptor:;
  constant slot socket-address :: <socket-address>,
    required-init-keyword: address:;
  constant slot socket-input-buffer :: <socket-buffer> = make(<socket-buffer>),
    init-keyword: input-buffer:;
end class;

define method make
    (class :: subclass(<socket>), #rest initargs, #key address) => (sock :: <socket>)
  apply(next-method, class,
        address: as(<socket-address>, address), // convert strings
        initargs)
end method;

// Return sock's descriptor. If sock has been closed (or is not yet initialized), signal
// <socket-error>, or return #f if `error?` is false.
define function socket-descriptor
    (sock :: <socket>, #key error? :: <boolean> = #t) => (fd :: <uint?>)
  sock.%descriptor
    | (error? & socket-error("%= is closed", sock))
end function;

// Close sock without signalling an error. This is for cleaning up after an error has
// already been signalled, when an error from close would hide the original one.
define function close-quietly (sock :: <socket>) => ()
  block ()
    close(sock)
  exception (<socket-error>)
    #f
  end;
end function;

// Bind a variable to a socket, execute a body, and close the socket when the body exits,
// whether it returns normally or exits non-locally (for example, because an error was
// signalled). More than one socket may be bound; they are closed in reverse order.
//
//   with-socket (client = make(<tcp-client-socket>, address: "example.com", port: 80))
//     send-bytes(client, "GET / HTTP/1.0\r\n\r\n");
//     receive-line(client)
//   end
//
// The values of the body are returned. If the init expression signals an error there is
// no socket to close. A socket that was closed in the body is not closed again.
define macro with-socket
  { with-socket () ?:body end }
    => { ?body }
  { with-socket (?var:variable = ?init:expression, ?more:*) ?:body end }
    => { let sock = #f;
         block ()
           sock := ?init;
           let ?var = sock;
           with-socket (?more) ?body end
         cleanup
           sock & close(sock);
         end }
end macro;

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
  send-bytes(socket-descriptor(sock), bytes,
             start: start, end: epos, address: address, port: port)
end method;

// Read data available on the socket into `sock`s buffer.  On exit, the socket's input
// buffer will contain (additional) new data unless end-of-input is encountered without
// having read any bytes. (For example, the previous call read all the data and the
// connection was closed.)
//
// If `count` is false `receive-bytes` returns after the first request to the OS for more
// data, otherwise requests are made until `count` bytes have been received or the socket
// is closed.
//
// `sock` may also be a socket descriptor, in which case the `buffer:` keyword argument
// (a `<socket-buffer>`) is required and data is read into it instead.
//
// Signals an instance of `<socket-error>` if a system call fails.
define open generic receive-bytes
    (sock :: <socket-designator>, #key count, buffer)
 => (nbytes :: <uint>, peer-address :: <socket-address?>, peer-port :: <port?>);

define constant <byte?> = false-or(<byte>);

define open generic receive-byte
    (sock :: <socket>) => (byte :: <byte?>);

define method receive-byte
    (sock :: <socket>) => (byte :: <byte?>)
  let buf = sock.socket-input-buffer;
  if (buf.available-bytes == 0)
    receive-bytes(sock);
  end;
  if (buf.available-bytes > 0)
    let byte = buf.buffer-data[buf.buffer-bpos];
    inc!(buf.buffer-bpos);
    byte
  end
end method;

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
  let (data, bpos, epos, newline?)
    = receive-line-bounds(sock, eol-rule: eol-rule);
  values(copy-as-string(data, bpos, epos), newline?)
end method;

// Like `receive-line` but does not copy the line; instead the returned `data` is the
// input buffer's buffer-data slot.  This is useful as an optimization if you know that
// you will immediately parse or otherwise copy parts of the line.
//
// It is up to the caller to use the `data` before making any other call that would
// affect the socket's input buffer. Upon return the input buffer's `buffer-bpos` has
// been moved past `epos`. In other words the line has been consumed.
//
// Values:
//   data - the socket's input buffer's `buffer-data` slot, returned as a convenience.
//   bpos - the start index of the line in `data`.
//   epos - the end index of the line in `data`, excluding any line end sequence.
//   newline? - true if the line terminated with a newline sequence.
define open generic receive-line-bounds
    (sock :: <socket>, #key eol-rule)
 => (data :: <byte-vector>, bpos :: <uint>, epos :: <uint>, newline? :: <boolean>);

define method receive-line-bounds
    (sock :: <socket>, #key eol-rule :: <eol-rule> = $crlf-or-lf)
 => (data :: <byte-vector>, bpos :: <uint>, epos :: <uint>, newline? :: <boolean>);
  let crlf-ok? = eol-rule ~== $lf-only;
  let buf :: <socket-buffer> = sock.socket-input-buffer;
  // `scanned` is the number of bytes after buffer-bpos that are known not to contain a
  // line end.  It is relative to bpos because buffer-ensure-space may move the data.
  iterate loop (scanned :: <uint> = 0)
    // Re-read the buffer state on each iteration since buffer-ensure-space and
    // receive-bytes may replace the data vector or move bpos/epos.
    let data :: <byte-vector> = buf.buffer-data;
    let bpos :: <uint> = buf.buffer-bpos;
    let epos :: <uint> = buf.buffer-epos;
    let lf-pos = position(data, $lf, start: bpos + scanned, end: epos);
    if (lf-pos)
      let cr? = crlf-ok? & lf-pos > bpos & data[lf-pos - 1] == $cr;
      if (cr?)
        buf.buffer-bpos := lf-pos + 1;
        values(data, bpos, lf-pos - 1, #t)
      elseif (eol-rule == $crlf-only)
        // A bare LF is part of the line; keep looking after it.
        loop(lf-pos + 1 - bpos)
      else
        buf.buffer-bpos := lf-pos + 1;
        values(data, bpos, lf-pos, #t)
      end
    else
      if (buf.buffer-full-at-end?)
        buffer-ensure-space(buf);
      end;
      // Read more data into the buffer and check again for a line end.
      let n = receive-bytes(sock);
      if (n == 0)
        // End of input: return whatever unconsumed data remains as the last line.
        let data :: <byte-vector> = buf.buffer-data;
        let bpos :: <uint> = buf.buffer-bpos;
        let epos :: <uint> = buf.buffer-epos;
        buf.buffer-bpos := epos;
        values(data, bpos, epos, #f)
      else
        loop(epos - bpos)
      end
    end
  end iterate
end method;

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
  socket-option(socket-descriptor(sock), option)
end method;

define method socket-option-setter
    (new-value, sock :: <socket>, option :: <socket-option>)
 => (new-value)
  socket-option(socket-descriptor(sock), option) := new-value
end method;
