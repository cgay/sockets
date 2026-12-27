Module: tls-sockets-impl


// What a number of connections have in common. A program usually needs only one. It can be used by
// many threads at the same time.
define abstract class <tls-context> (<closable-object>)
  // #f after it's closed.
  slot %pointer :: false-or(<ssl-ctx*>) = #f;
end class;

define sealed class <tls-client-context> (<tls-context>)
  constant slot %verify? :: <boolean> = #t,
    init-keyword: verify?:;
end class;

define sealed class <tls-server-context> (<tls-context>)
end class;

define constant <tls-version> = one-of(#"tls-1.2", #"tls-1.3");

define method initialize
    (context :: <tls-context>,
     #key protocols :: <sequence> = #[], minimum-version :: <tls-version> = #"tls-1.2")
 => ()
  next-method();
  let pointer = c-tls-context-new(if (instance?(context, <tls-server-context>)) 1 else 0 end,
                                  if (minimum-version == #"tls-1.3") 13 else 12 end);
  if (null-pointer?(pointer))
    tls-error(<tls-error>, "can't make a TLS context: %s", openssl-message());
  end;
  context.%pointer := pointer;
  closing-on-failure (context)
    if (~empty?(protocols))
      let encoded = encode-protocols(protocols);
      let ok = with-object-byte-storage (address = encoded)
                 c-tls-context-set-protocols(pointer, address, encoded.size)
               end;
      if (ok == 0)
        tls-error(<tls-error>, "can't set the TLS protocols: %s", openssl-message());
      end;
    end;
  end;
end method;

// Return the names with the length of each in a byte before it (RFC 7301, section 3.1).
define function encode-protocols (protocols :: <sequence>) => (encoded :: <byte-string>)
  for (protocol in protocols)
    if (~instance?(protocol, <byte-string>) | empty?(protocol) | protocol.size > 255)
      tls-error(<tls-error>, "invalid protocol %=; it must be a string of 1 to 255 characters",
                protocol);
    end;
  end;
  apply(concatenate, "",
        map(method (protocol)
              concatenate(make(<byte-string>, size: 1, fill: as(<character>, protocol.size)),
                          protocol)
            end,
            protocols))
end function;

define method initialize
    (context :: <tls-client-context>, #key verify? :: <boolean> = #t, certificate-authorities)
 => ()
  next-method();
  closing-on-failure (context)
    if (verify?)
      let file = if (certificate-authorities) as(<string>, certificate-authorities) else "" end;
      if (c-tls-context-set-verify(context.%pointer, file) ~== 1)
        tls-error(<tls-error>, "can't load the certificate authorities%s%s: %s",
                  if (file = "") "" else " in " end, file, openssl-message());
      end;
    elseif (certificate-authorities)
      tls-error(<tls-error>, "certificate-authorities: isn't used if verify?: is #f");
    end;
  end;
end method;

define method initialize
    (context :: <tls-server-context>, #key certificate-file, key-file) => ()
  next-method();
  closing-on-failure (context)
    if (~certificate-file | ~key-file)
      tls-error(<tls-error>, "a TLS server needs certificate-file: and key-file:");
    end;
    let certificate-file = as(<string>, certificate-file);
    let key-file = as(<string>, key-file);
    if (c-tls-context-use-certificate(context.%pointer, certificate-file) == 0)
      tls-error(<tls-error>, "can't load the certificate in %s: %s",
                certificate-file, openssl-message());
    end;
    if (c-tls-context-use-key(context.%pointer, key-file) == 0)
      tls-error(<tls-error>, "can't use the key in %s: %s", key-file, openssl-message());
    end;
  end;
end method;

define function context-pointer (context :: <tls-context>) => (pointer :: <ssl-ctx*>)
  context.%pointer
    | tls-error(<tls-error>, "%= is closed", context)
end function;

// Use `other` for clients that ask for a server with the given name. If the name starts with "*."
// that matches any one label. The first match is used, and `context` itself if there is none.
// This must not be called after `context` is in use.
define function add-server-name
    (context :: <tls-server-context>, name :: <string>, other :: <tls-server-context>) => ()
  if (c-tls-context-add-name(context.context-pointer, name, other.context-pointer) == 0)
    tls-error(<tls-error>, "can't add a server name");
  end;
end function;

// Connections that are using the context aren't affected.
define method close (context :: <tls-context>, #key abort? :: <boolean>) => ()
  ignore(abort?);
  let pointer = context.%pointer;
  if (pointer)
    context.%pointer := #f;
    c-tls-context-free(pointer);
  end;
end method;
