Module: tls-client
Synopsis: Fetches a page from a web server that uses TLS and prints the response

// Usage: tls-client host [port [path [certificate-authorities-file]]]


define function main (host :: <string>, #key port = "443", path = "/", authorities) => ()
  let context = make(<tls-client-context>,
                     certificate-authorities: authorities, protocols: #("http/1.1"));
  let port = string-to-integer(port);
  with-socket (sock = start-tls(make(<tcp-client-socket>, address: host, port: port, timeout: 30),
                                context, host-name: host),
               stream = make(<socket-stream>, socket: sock))
    format-out("%s, %s\n\n", sock.tls-version, sock.tls-protocol | "no protocol");
    write(stream, concatenate("GET ", path, " HTTP/1.1\r\nHost: ", host,
                              "\r\nConnection: close\r\n\r\n"));
    while (~stream-at-end?(stream))
      format-out("%s", read-to-end(stream));
    end;
  end;
end function;

begin
  let arguments = application-arguments();
  let keywords = #[#"port", #"path", #"authorities"];
  if (empty?(arguments) | arguments.size > 4)
    format-out("usage: tls-client host [port [path [certificate-authorities-file]]]\n");
    exit-application(2);
  end;
  let options = make(<stretchy-vector>);
  for (argument in copy-sequence(arguments, start: 1), keyword in keywords)
    add!(options, keyword);
    add!(options, argument);
  end;
  apply(main, arguments[0], options);
end;
