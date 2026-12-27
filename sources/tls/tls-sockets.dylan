Module: tls-sockets-impl


// One end of a connection that uses TLS. Made only by start-tls.
//
// One thread may send while another receives, as with other sockets, but OpenSSL doesn't allow two
// threads to use a connection at once. So the lock is held for each call to OpenSSL. None of those
// waits for the network, because the descriptor is in non-blocking mode.
define sealed class <tls-socket> (<client-socket>)
  constant slot %lock :: <simple-lock> = make(<simple-lock>);
  // #f after it's closed.
  slot %ssl :: false-or(<ssl*>) = #f;
  // After an error in TLS nothing more can be sent, not even to say that it's the end.
  slot %output-ok? :: <boolean> = #t;
  // The whole contents of a record fit in this.
  inherited slot socket-input-buffer
    = make(<socket-buffer>, data: make(<byte-vector>, size: 16384, fill: 0));
end class;

// Start using TLS on a connected socket, and return a new socket to use in its place. `sock` is
// closed, in effect, even if this signals an error.
define function start-tls
    (sock :: <client-socket>, context :: <tls-context>,
     #key host-name :: false-or(<string>), timeout :: <timeout> = sock.socket-timeout)
 => (tls-sock :: <tls-socket>)
  let server? = instance?(context, <tls-server-context>);
  let done? = #f;
  block ()
    if (server? & host-name)
      tls-error(<tls-error>, "host-name: is only for clients");
    elseif (~server? & context.%verify? & ~host-name)
      tls-error(<tls-error>, "host-name: is required, to verify the server's certificate");
    end;
    let buffer = sock.socket-input-buffer;
    if (buffer.buffer-epos > buffer.buffer-bpos)
      // Otherwise someone could insert data that seems to have been encrypted.
      tls-error(<tls-error>, "data was received before TLS was started");
    end;
    let pointer = context.context-pointer;
    if (instance?(sock, <tcp-client-socket>))
      // Each record is sent whole, so there is no benefit in delaying part of one.
      socket-option(sock, $tcp-nodelay) := 1;
    end;
    let tls-sock = make(<tls-socket>,
                        address: sock.socket-address, timeout: sock.socket-timeout,
                        descriptor: release-descriptor(sock));
    done? := #t;
    closing-on-failure (tls-sock)
      connect-ssl(tls-sock, pointer, server?, host-name);
      call-openssl(tls-sock, "TLS handshake", c-tls-handshake, timeout-deadline(timeout), timeout);
    end;
    tls-sock
  cleanup
    if (~done?)
      close-quietly(sock);
    end;
  end
end function;

define function connect-ssl
    (sock :: <tls-socket>, context :: <ssl-ctx*>, server? :: <boolean>,
     host-name :: false-or(<string>))
 => ()
  let host = host-name | "";
  if (host.size > 0 & host.last == '.')
    host := copy-sequence(host, end: host.size - 1); // Certificates don't have it.
  end;
  if (host-name & (empty?(host) | member?('\0', host)))
    tls-error(<tls-error>, "invalid host name %=", host-name);
  end;
  let ssl = c-tls-new(context, sock.socket-descriptor, if (server?) 1 else 0 end, host);
  if (null-pointer?(ssl))
    tls-error(<tls-error>, "can't start TLS: %s", openssl-message());
  end;
  sock.%ssl := ssl;
end function;

// Call `fn` with the SSL* until it doesn't have to wait. Returns its result, which isn't negative.
define function call-openssl
    (sock :: <tls-socket>, operation :: <string>, fn :: <function>,
     deadline :: false-or(<integer>), timeout :: <timeout>)
 => (result :: <integer>)
  iterate loop ()
    let (status, errno) = call-with-ssl(sock, fn);
    select (status)
      $want-read =>
        wait-for-descriptor(sock, operation, #t, deadline, timeout);
        loop();
      $want-write =>
        wait-for-descriptor(sock, operation, #f, deadline, timeout);
        loop();
      $failed =>
        sock.%output-ok? := #f;
        let message = openssl-message();
        let problem = ssl-string(sock, c-tls-certificate-problem);
        if (problem)
          tls-error(<tls-certificate-error>, "%s failed: the certificate isn't valid: %s",
                    operation, problem);
        else
          tls-error(<tls-error>, "%s failed: %s", operation, message);
        end;
      $system =>
        sock.%output-ok? := #f;
        unix-socket-error(operation, errno: errno);
      $truncated =>
        sock.%output-ok? := #f;
        tls-error(<tls-truncation-error>, "%s failed: the connection was closed without warning",
                  operation);
      otherwise =>
        status;
    end select
  end iterate
end function;

define function call-with-ssl
    (sock :: <tls-socket>, fn :: <function>) => (status :: <integer>, errno :: <integer>)
  with-lock (sock.%lock)
    let ssl = sock.%ssl | socket-error("%= is closed", sock);
    let status :: <integer> = fn(ssl);
    values(status, if (status == $system) c-errno() else 0 end)
  end
end function;

define function wait-for-descriptor
    (sock :: <tls-socket>, operation :: <string>, input? :: <boolean>,
     deadline :: false-or(<integer>), timeout :: <timeout>)
 => ()
  let (input-ready?, output-ready?)
    = wait-for-socket(sock.socket-descriptor, input?: input?, output?: ~input?,
                      timeout: deadline-timeout(deadline, timeout));
  if (~input-ready? & ~output-ready?)
    socket-timeout-error(operation, timeout);
  end;
end function;


// --------------------------------------------------------------------------------
// The protocol for sockets

define method receive-bytes
    (sock :: <tls-socket>,
     #key count :: <uint?>, buffer, timeout :: <timeout> = sock.socket-timeout)
 => (nbytes :: <uint>, peer-address == #f, peer-port == #f)
  if (buffer)
    socket-error("the buffer: argument is only for use with a socket descriptor;"
                   " a <socket> always uses its own input buffer");
  end;
  let buffer = sock.socket-input-buffer;
  let deadline = timeout-deadline(timeout);
  buffer-ensure-space(buffer, count: count);
  iterate loop (got :: <integer> = 0)
    if (got > 0 & (~count | got >= count))
      values(got, #f, #f)
    else
      if (buffer.buffer-epos == buffer.buffer-data.size)
        buffer-ensure-space(buffer);
      end;
      local method read-record (ssl)
              let data = buffer.buffer-data;
              let epos = buffer.buffer-epos;
              let space = data.size - epos;
              with-object-byte-storage (address = data)
                c-tls-read(ssl, address, epos,
                           if (count) min(space, count - got) else space end)
              end
            end;
      let nbytes = call-openssl(sock, "TLS receive", read-record, deadline, timeout);
      if (nbytes == 0)
        values(got, #f, #f)     // The other side said that it has sent everything.
      else
        buffer.buffer-epos := buffer.buffer-epos + nbytes;
        loop(got + nbytes)
      end
    end
  end
end method;

define method send-bytes
    (sock :: <tls-socket>, bytes :: <bytes>,
     #key start :: <uint> = 0, end: epos :: <uint> = bytes.size, address, port,
          timeout :: <timeout> = sock.socket-timeout)
 => ()
  if (address | port)
    socket-error("address: and port: can't be used with a <tls-socket>");
  elseif (start > epos | epos > bytes.size)
    socket-error("invalid range, %d to %d, for sending %d bytes", start, epos, bytes.size);
  elseif (~sock.%output-ok?)
    socket-error("%= can't send any more, because of an earlier error", sock);
  end;
  let deadline = timeout-deadline(timeout);
  let bpos :: <integer> = start;
  let done? = #f;
  block ()
    while (bpos < epos)
      local method write-record (ssl)
              with-object-byte-storage (address = bytes)
                c-tls-write(ssl, address, bpos, epos - bpos)
              end
            end;
      bpos := bpos + call-openssl(sock, "TLS send", write-record, deadline, timeout);
    end;
    done? := #t;
  cleanup
    if (~done?)
      // Part of a record may have been sent, and nothing else can be sent before the rest.
      sock.%output-ok? := #f;
    end;
  exception (err :: <socket-error>)
    err.socket-error-bytes-sent := bpos - start;
    error(err);
  end;
end method;

// Input on the descriptor may be only part of a record, or something for TLS itself, so this looks
// for data rather than only at the descriptor.
define method wait-for-socket
    (sock :: <tls-socket>, #key input? :: <boolean> = #t, output? :: <boolean>,
                                timeout :: <timeout>)
 => (input-ready? :: <boolean>, output-ready? :: <boolean>)
  let deadline = timeout-deadline(timeout);
  let fd = sock.socket-descriptor;
  let buffer = sock.socket-input-buffer;
  local
    method data? () => (data? :: <boolean>)
      buffer.buffer-epos > buffer.buffer-bpos
        // End of input and errors count too.
        | call-with-ssl(sock, c-tls-peek) ~== $want-read
    end,
    method loop () => (input-ready? :: <boolean>, output-ready? :: <boolean>)
      if (input? & data?())
        let (_, output-ready?)
          = if (output?)
              wait-for-socket(fd, input?: #f, output?: #t, timeout: 0)
            else
              values(#f, #f)
            end;
        values(#t, output-ready?)
      else
        let (descriptor-ready?, output-ready?)
          = wait-for-socket(fd, input?: input?, output?: output?,
                            timeout: deadline-timeout(deadline, timeout));
        if (output-ready?)
          values(input? & descriptor-ready? & data?(), #t)
        elseif (descriptor-ready?)
          loop()
        else
          values(#f, #f)
        end
      end
    end;
  loop()
end method;

// For output, this tells the other side that there is no more to come. It can still send.
define method shutdown
    (sock :: <tls-socket>, direction :: one-of(#"input", #"output", #"both")) => ()
  if (direction ~== #"input" & sock.%output-ok?)
    let timeout = sock.socket-timeout;
    call-openssl(sock, "TLS shutdown", c-tls-shutdown, timeout-deadline(timeout), timeout);
    sock.%output-ok? := #f;
  end;
  if (direction ~== #"output")
    shutdown(sock.socket-descriptor, direction);
  end;
end method;

// Unless `abort?` is true, first tell the other side that this is the end, if that's possible
// without waiting.
define method close (sock :: <tls-socket>, #key abort? :: <boolean>) => ()
  with-lock (sock.%lock)
    let ssl = sock.%ssl;
    if (ssl)
      if (sock.%output-ok? & ~abort?)
        c-tls-shutdown(ssl);
      end;
      sock.%ssl := #f;
      c-tls-free(ssl);
    end;
  end;
  next-method();
end method;


// --------------------------------------------------------------------------------
// Information about a connection

define constant $string-size :: <integer> = 256;

// Return the string that `fn`, from tls-helpers.c, stores in a buffer, or #f if there is none.
define function ssl-string
    (sock :: <tls-socket>, fn :: <function>) => (string :: false-or(<byte-string>))
  let buffer = make(<byte-string>, size: $string-size);
  let length = call-with-ssl(sock,
                             method (ssl)
                               with-object-byte-storage (address = buffer)
                                 fn(ssl, address, $string-size)
                               end
                             end);
  length > 0 & copy-sequence(buffer, end: length)
end function;

// Return the protocol that both sides agreed to use inside TLS, or #f.
define function tls-protocol (sock :: <tls-socket>) => (protocol :: false-or(<byte-string>))
  ssl-string(sock, c-tls-protocol)
end function;

// Return the name of the server that the client asked for, or #f if it didn't say.
define function tls-server-name (sock :: <tls-socket>) => (name :: false-or(<byte-string>))
  ssl-string(sock, c-tls-server-name)
end function;

// Return the version of TLS, such as "TLSv1.3".
define function tls-version (sock :: <tls-socket>) => (version :: <byte-string>)
  ssl-string(sock, c-tls-version)
end function;
