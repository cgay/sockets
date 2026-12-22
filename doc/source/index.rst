Sockets
=======

A sockets library for Dylan.

.. toctree::
   :maxdepth: 2
   :caption: Contents:

.. current-library:: sockets
.. current-module:: sockets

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

   :keyword required socket: The :class:`<client-socket>` to use. UDP sockets are not allowed.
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
