TLS
===

.. current-library:: tls-sockets
.. current-module:: tls-sockets

The ``tls-sockets`` library adds encryption to connections with TLS, the protocol that ``https``
uses. It needs OpenSSL, 1.1.1 or later. It is separate from the ``sockets`` library so that programs
that don't use TLS don't need OpenSSL.

First connect in the usual way, and then use :func:`start-tls` to get a :class:`<tls-socket>`, which
is used in place of the original socket. To send a request to a web server, and read a line of the
response:

.. code-block:: dylan

   let context = make(<tls-client-context>);
   let tcp = make(<tcp-client-socket>, address: "example.com", port: 443, timeout: 30);
   with-socket (sock = start-tls(tcp, context, host-name: "example.com"))
     send-bytes(sock, "GET / HTTP/1.0\r\nHost: example.com\r\n\r\n");
     receive-line(sock)
   end

In a server:

.. code-block:: dylan

   let context = make(<tls-server-context>,
                      certificate-file: "cert.pem", key-file: "key.pem");
   with-socket (server = make(<tcp-server-socket>, address: "0.0.0.0", port: 7000))
     while (#t)
       let tcp = accept(server);
       make(<thread>,
            function: method ()
                        with-socket (sock = start-tls(tcp, context, timeout: 10))
                          ...
                        end
                      end);
     end;
   end

:func:`start-tls` waits for the client, so call it in the thread that serves the connection, as here,
and not in the one that accepts connections. Give it a timeout too.

The examples in ``examples/tls`` are complete programs.

Contexts
--------

A context has the settings for any number of connections. Making one reads files, so a program should
normally make it once, and not for each connection. Many threads may use it at the same time.

.. class:: <tls-context>
   :abstract:

   :superclasses: :class:`<closable-object>`

   :keyword protocols: A :drm:`<sequence>` of the names of protocols that can be used inside TLS, such
     as ``#("h2", "http/1.1")``, in order of preference. The two sides agree on one of them with ALPN
     (:rfc:`7301`), and the server's order of preference counts. If both sides have protocols but none
     in common, the connection fails. The default is not to use this.
   :keyword minimum-version: The oldest version of TLS to allow: ``#"tls-1.2"``, the default, or
     ``#"tls-1.3"``.

   Use ``close`` to free the memory that a context uses. Connections that already use it aren't
   affected. A context that isn't closed is never freed.

.. class:: <tls-client-context>
   :sealed:

   Settings for connections to servers.

   :superclasses: :class:`<tls-context>`

   :keyword verify?: Whether to check that the server's certificate is valid and is for the name given
     to :func:`start-tls`. The default is :drm:`#t`. With :drm:`#f` the data is encrypted, but there is
     no way to tell who the other side is, so use that only for testing.
   :keyword certificate-authorities: The name of a file, in PEM format, that has the certificates of
     the authorities to trust. An instance of :drm:`<string>` or ``<file-locator>``. The default is
     those that OpenSSL is configured to use, which are normally the system's.

   :conditions: Signals :class:`<tls-error>` if the file can't be used.

.. class:: <tls-server-context>
   :sealed:

   Settings for connections from clients. They aren't asked for certificates.

   :superclasses: :class:`<tls-context>`

   :keyword required certificate-file: The name of a file, in PEM format, that has the server's
     certificate, followed by any intermediate certificates. An instance of :drm:`<string>` or
     ``<file-locator>``.
   :keyword required key-file: The name of a file, in PEM format, that has the certificate's private
     key. It can't be protected by a password.

   :conditions: Signals :class:`<tls-error>` if either file can't be used, or the key isn't for the
     certificate.

.. function:: add-server-name

   Adds another certificate to a server, for when it has more than one name. Clients say which name
   they want.

   :signature: add-server-name *context* *name* *other* => ()
   :parameter context: An instance of :class:`<tls-server-context>`, which is used for names that
     haven't been added. This must not be called after it has been used for a connection.
   :parameter name: A :drm:`<string>`. If it starts with ``*.`` that stands for any one label, so
     ``*.example.com`` matches ``www.example.com`` but not ``example.com`` or ``a.b.example.com``. If
     more than one name matches, the first that was added is used.
   :parameter other: An instance of :class:`<tls-server-context>`. Its certificate and protocols are
     used. ``minimum-version:`` always comes from *context*.

Connections
-----------

.. function:: start-tls

   Starts to use TLS on a connection, and returns a new socket to use in place of the original.

   :signature: start-tls *socket* *context* #key *host-name* *timeout* => *tls-socket*
   :parameter socket: A connected :class:`<client-socket>` for a stream, such as a
     :class:`<tcp-client-socket>`. It is closed as far as its other users can tell, because the new
     socket takes over the connection. If there is an error the connection is closed.
   :parameter context: An instance of :class:`<tls-client-context>` or :class:`<tls-server-context>`,
     which determines which side of the connection this is.
   :parameter #key host-name: The name or IP address of the server, which its certificate must have.
     A name is also sent to the server, unencrypted, so that it can choose a certificate. Required in
     a client unless ``verify?:`` is :drm:`#f` in the context, and not allowed in a server.
   :parameter #key timeout: How long to wait for the other side, in seconds, or :drm:`#f` to wait
     forever. The default is the timeout of *socket*, which the new socket has too.
   :value tls-socket: An instance of :class:`<tls-socket>`.

   :conditions: :class:`<tls-certificate-error>` if the server's certificate isn't valid, another
     :class:`<tls-error>` if TLS can't be used for some other reason, and
     :class:`<socket-timeout-error>` if it takes too long.

   Some protocols start without encryption. If any data has been received that hasn't been consumed
   when this is called, it signals :class:`<tls-error>`, because it would be a mistake to treat that
   data as if it had been encrypted.

   In TLS 1.3 a client finishes before the server does. If the server then rejects the connection, the
   client finds out when it next receives.

.. class:: <tls-socket>
   :sealed:

   One end of a connection that uses TLS. Only :func:`start-tls` makes these.

   :superclasses: :class:`<client-socket>`

   It can be used like any other :class:`<client-socket>`, including in a :class:`<socket-stream>`,
   with these differences:

   * :gf:`receive-bytes` returns 0 only if the other side said that it had finished. If the connection
     just ends, it signals :class:`<tls-truncation-error>`.
   * :gf:`send-bytes` and :gf:`receive-bytes` don't accept ``flags:``.
   * After an error in :gf:`send-bytes`, including a timeout, nothing more can be sent. Part of an
     encrypted message may have been, and it's not possible to send anything else before the rest.
   * :gf:`wait-for-socket` waits for data that can be received. The descriptor may have input when the
     socket doesn't, because TLS sends messages of its own. It may also have none when the socket does,
     because some data has been decrypted but not yet received. So don't use only the descriptor to wait
     for input: first check with a timeout of 0.
   * :gf:`shutdown` for output tells the other side that there is no more data, but doesn't shut down
     the output of the underlying socket.
   * ``close`` tells the other side that this is the end, if it can without waiting, unless
     ``abort?:`` is true.

   One thread may send while another receives, but two threads must not send at the same time, or
   receive at the same time.

.. function:: tls-protocol

   Returns the protocol that the two sides agreed to use inside TLS.

   :signature: tls-protocol *socket* => *protocol*
   :parameter socket: An instance of :class:`<tls-socket>`.
   :value protocol: One of the ``protocols:`` in the context, or :drm:`#f` if either side had none.

.. function:: tls-server-name

   Returns the name of the server that the client asked for.

   :signature: tls-server-name *socket* => *name*
   :parameter socket: An instance of :class:`<tls-socket>`.
   :value name: A :drm:`<string>`, or :drm:`#f` if it didn't ask for one, for example because it used
     an IP address.

.. function:: tls-version

   Returns the version of TLS that is being used.

   :signature: tls-version *socket* => *version*
   :parameter socket: An instance of :class:`<tls-socket>`.
   :value version: A :drm:`<string>`, such as ``"TLSv1.3"``.

Errors
------

Errors in the connection itself are signalled as they are for other sockets.

.. class:: <tls-error>

   Something went wrong in TLS.

   :superclasses: :class:`<socket-error>`

.. class:: <tls-certificate-error>

   The server's certificate isn't valid, wasn't issued by an authority that is trusted, or is for
   another name.

   :superclasses: :class:`<tls-error>`

.. class:: <tls-truncation-error>

   The connection ended although the other side didn't say that it had finished. Some programs never
   say so, but it could also mean that someone else cut off the rest. If the data shows where it ends,
   as most HTTP responses do, that doesn't matter.

   :superclasses: :class:`<tls-error>`
