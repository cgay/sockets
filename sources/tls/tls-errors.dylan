Module: tls-sockets-impl


// An error in TLS itself. Errors from the connection that it uses are signalled as the usual
// subclasses of <socket-error>.
define class <tls-error> (<socket-error>) end;

// The server's certificate can't be trusted, or is for some other name.
define class <tls-certificate-error> (<tls-error>) end;

// The connection was closed without the message that says that all the data has been sent. Either
// the other side didn't bother, or someone else cut it off.
define class <tls-truncation-error> (<tls-error>) end;

define function tls-error
    (class :: subclass(<tls-error>), format-string :: <string>, #rest format-arguments)
 => (will-never-return :: <bottom>)
  error(make(class, format-string: format-string, format-arguments: format-arguments));
end function;

// Return OpenSSL's description of the error in the last call by this thread.
define function openssl-message () => (message :: <string>)
  let size = 256;
  let message = make(<byte-string>, size: size, fill: '\0');
  with-object-byte-storage (address = message)
    c-tls-error-message(address, size);
  end;
  copy-sequence(message, end: position(message, '\0') | size)
end function;

// Execute body; if it exits non-locally, close `object`, because the caller won't get it.
define macro closing-on-failure
  { closing-on-failure (?object:expression) ?:body end }
    => { let done? = #f;
         block ()
           ?body;
           done? := #t;
         cleanup
           if (~done?)
             close(?object, abort?: #t);
           end;
         end }
end macro;
