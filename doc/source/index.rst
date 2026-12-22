Sockets
=======

A sockets library for Dylan.

.. toctree::
   :maxdepth: 2
   :caption: Contents:

.. current-library:: sockets
.. current-module:: sockets

Unix domain sockets
-------------------

Unix domain sockets connect processes on the same machine. The address is the pathname of
a file rather than a host and port. ``address:`` may be a string, a ``<file-locator>``, or
a :class:`<unix-address>`. A string is always taken to be a pathname, even if it has no
slash in it. The TCP and UDP classes signal :class:`<socket-error>` if given a
:class:`<unix-address>` or a string that contains a slash.

.. code-block:: dylan

   with-socket (server = make(<unix-server-socket>, address: "/tmp/my.sock"),
                client = make(<unix-client-socket>, address: "/tmp/my.sock"),
                peer = accept(server))
     send-bytes(client, "hello\n");
     receive-line(peer)
   end

``accept``, ``send-bytes``, ``receive-bytes``, timeouts, and :class:`<socket-stream>` work
as they do for TCP sockets. Where a function returns a port, it is 0. The address of a
socket that isn't bound to a pathname, which includes most clients, has an
``address-string`` of ``""``.

Closing a socket deletes the file it created. If a server is killed its file is left
behind, and the next attempt to use the same address signals
:class:`<address-in-use-error>`. To have such a file deleted, use ``remove-stale-file?:``.

.. class:: <unix-server-socket>

   Listens for connections on a pathname.

   :superclasses: :class:`<server-socket>`

   :keyword required address: The pathname to create.
   :keyword backlog: The maximum number of connections waiting to be accepted.
   :keyword remove-stale-file?: If true, and the pathname is a socket file that no socket is
     using any more, delete it and try again. A file that isn't a socket, or that belongs
     to a running server, is not deleted. The default is ``#f``, because if two servers
     start at the same moment one could delete the other's new file.
   :keyword timeout: The default timeout in seconds, or ``#f`` to wait forever.

.. class:: <unix-client-socket>

   A connection to a :class:`<unix-server-socket>`. Also returned by ``accept``.

   :superclasses: :class:`<client-socket>`

   :keyword required address: The pathname of the server.
   :keyword timeout: The default timeout in seconds, or ``#f`` to wait forever. This
     includes the time to connect.

   If the server has too many connections waiting to be accepted, connecting waits on Linux,
   but on macOS it signals :class:`<connection-refused-error>`, as it does if there is no
   server.

.. class:: <unix-datagram-server-socket>

   Receives datagrams sent to a pathname. ``receive-bytes`` receives one datagram and also
   returns the sender's address. Pass that address to ``send-bytes`` to reply.

   :superclasses: :class:`<server-socket>`

   :keyword required address: The pathname to create.
   :keyword remove-stale-file?: As for :class:`<unix-server-socket>`.
   :keyword timeout: The default timeout in seconds, or ``#f`` to wait forever.

.. class:: <unix-datagram-client-socket>

   Sends datagrams to a :class:`<unix-datagram-server-socket>`. Unlike UDP datagrams they
   are not lost or reordered. If the server doesn't keep up, sending waits.

   :superclasses: :class:`<client-socket>`

   :keyword required address: The pathname of the server.
   :keyword local-address: A pathname to create for this socket. It is needed to receive
     replies, and must be different for each client.
   :keyword remove-stale-file?: As for :class:`<unix-server-socket>`, but applies to
     ``local-address:``.
   :keyword timeout: The default timeout in seconds, or ``#f`` to wait forever.

Streams
-------

To use a connected client socket with code written for Dylan streams, such as
``read-line``, ``write``, and ``format``, wrap it in a :class:`<socket-stream>`:

.. code-block:: dylan

   with-socket (sock = make(<tcp-client-socket>, address: "example.com", port: 80),
                stream = make(<socket-stream>, socket: sock))
     format(stream, "GET %s HTTP/1.0\r\n\r\n", "/");
     read-line(stream)
   end

The functions that operate on streams are exported from the ``streams`` and ``format``
modules of the ``io`` library.

.. class:: <socket-stream>

   A buffered stream that reads from and writes to a client socket.

   :superclasses: :class:`<double-buffered-stream>`

   :keyword required socket: The :class:`<client-socket>` to use. Datagram sockets are not
     allowed.
   :keyword element-type: :class:`<byte-character>` (the default) or :class:`<byte>`.
   :keyword direction: ``#"input-output"`` (the default), ``#"input"``, or
     ``#"output"``.
   :keyword buffer-size: The size in bytes of the input buffer and of the output buffer.
   :keyword force-output-before-read?: Whether to send buffered output before waiting for
     input. The default is ``#t``. Use ``#f`` if one thread reads from the stream while
     another writes to it.

   Output is sent when the buffer fills, when ``force-output`` or ``close`` is called, and
   before waiting for input. Making a stream for a TCP socket turns on the socket's
   ``$tcp-nodelay`` option, so that output is then sent without delay.

   Closing the stream sends any buffered output and closes the socket. With ``abort?: #t``
   the buffered output is discarded instead.

   Network errors are signalled as instances of :class:`<socket-error>`. The socket's
   ``socket-timeout`` applies each time the stream receives or sends data, not to a stream
   operation as a whole. If an error interrupts an operation, data it had already read
   from the stream is lost, and the output that was being sent is discarded. Use
   ``receive-line`` if you need to retry reading a line after a timeout.

.. generic-function:: stream-socket

   Returns the socket used by a :class:`<socket-stream>`.

   :signature: stream-socket *stream* => *socket*
   :parameter stream: An instance of :class:`<socket-stream>`.
   :value socket: An instance of :class:`<client-socket>`.

Migrating from the network library
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

In Open Dylan's ``network`` library the client socket is itself a stream. Here the two are
separate objects, so only the code that makes the connection has to change:

* Replace ``make(<tcp-socket>, host: h, port: p)`` with
  ``make(<socket-stream>, socket: make(<tcp-client-socket>, address: h, port: p))``.
* On the server side, replace ``accept(server)`` with
  ``make(<socket-stream>, socket: accept(server))``.
* Pass ``element-type:``, ``direction:``, and ``force-output-before-read?:`` to the stream.
  They have the same meaning and defaults, except that server sockets don't accept
  ``element-type:``.
* ``start-sockets`` is not needed.

As in the ``network`` library, ``write-line`` and ``new-line`` write ``"\n"``. For protocols
that need CRLF line endings write ``"\r\n"`` explicitly. ``read-line`` accepts either.
