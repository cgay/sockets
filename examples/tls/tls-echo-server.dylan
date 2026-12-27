Module: tls-echo-server
Synopsis: Sends back each line that it receives, using TLS

// Usage: tls-echo-server port certificate-file key-file
//
// To make a certificate for trying this:
//
//   openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem \
//     -subj /CN=localhost -addext "subjectAltName=DNS:localhost"
//
// To connect to it:
//
//   openssl s_client -connect localhost:7000 -CAfile cert.pem -verify_return_error


// The handshake is done here, and not in the thread that accepts connections, so that a slow client
// doesn't delay the others.
define function serve (sock :: <client-socket>, context :: <tls-server-context>) => ()
  block ()
    with-socket (sock = start-tls(sock, context, timeout: 10))
      iterate loop ()
        let (line, newline?) = receive-line(sock);
        if (newline?)
          send-bytes(sock, concatenate(line, "\n"));
          loop();
        end;
      end;
    end;
  exception (err :: <socket-error>)
    format-err("%s\n", err);
  end;
end function;

begin
  let arguments = application-arguments();
  if (arguments.size ~= 3)
    format-out("usage: tls-echo-server port certificate-file key-file\n");
    exit-application(2);
  end;
  let context = make(<tls-server-context>,
                     certificate-file: arguments[1], key-file: arguments[2]);
  with-socket (server = make(<tcp-server-socket>,
                             address: "0.0.0.0", port: string-to-integer(arguments[0])))
    while (#t)
      let sock = accept(server);
      make(<thread>, function: curry(serve, sock, context));
    end;
  end;
end;
