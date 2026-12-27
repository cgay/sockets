Sockets
=======

A sockets library for Dylan.

.. toctree::
   :maxdepth: 2
   :caption: Contents:

   tls-sockets
   posix-sockets
   socket-extensions

.. current-library:: sockets
.. current-module:: sockets

The ``sockets`` module has the high-level API described here. To connect to a server, send
a request, and read a line of the response:

.. code-block:: dylan

   with-socket (sock = make(<tcp-client-socket>, address: "example.com", port: 80))
     send-bytes(sock, "GET / HTTP/1.0\r\n\r\n");
     receive-line(sock)
   end

A server that sends each line back to the client:

.. code-block:: dylan

   with-socket (server = make(<tcp-server-socket>, address: "0.0.0.0", port: 7000))
     while (#t)
       with-socket (sock = accept(server))
         iterate loop ()
           let (line, newline?) = receive-line(sock);
           if (newline?)
             send-bytes(sock, line);
             send-bytes(sock, "\n");
             loop()
           end;
         end;
       end;
     end;
   end

To use the functions that work on Dylan streams, such as ``read-line`` and ``format``, see
`Streams`_.

The library also has a ``posix-sockets`` module, a thin layer over the C functions. See
:doc:`posix-sockets`. For encrypted connections see :doc:`tls-sockets`. Several functions in the ``sockets`` module accept a socket descriptor,
an integer, in place of a :class:`<socket>` so that they can be used with that module.

Sockets
-------

.. class:: <socket>
   :open:
   :abstract:

   The superclass of all sockets.

   :superclasses: :class:`<closable-object>`

   :keyword required address: The address to connect to, or for server sockets, to listen
     on. An instance of :class:`<socket-address>`, or a string to convert to one.
   :keyword timeout: The initial value of :func:`socket-timeout`. The default is :drm:`#f`.
   :keyword input-buffer: The :class:`<socket-buffer>` for received data. By default a new one
     is made.
   :keyword descriptor: An existing socket descriptor to use rather than creating one. The
     socket takes ownership of the descriptor, and closes it when the socket is closed.

   Sockets must be closed with ``close``, or by :macro:`with-socket`. Closing a socket that is
   already closed does nothing. Using it in any other way signals :class:`<socket-error>`.
   The ``abort?:`` argument to ``close`` has no effect on a socket, only on a
   :class:`<socket-stream>`.

.. class:: <client-socket>
   :open:
   :abstract:

   A socket that communicates with one peer. Clients make them to connect to a server, and
   :gf:`accept` returns them to the server.

   :superclasses: :class:`<socket>`

.. class:: <server-socket>
   :abstract:

   A socket that waits at an address for clients.

   :superclasses: :class:`<socket>`

.. macro:: with-socket
   :statement:

   Binds variables to sockets, executes a body, and closes the sockets.

   :macrocall:
     .. parsed-literal::

        with-socket (`var` = `init`, ...)
          `body`
        end

   :parameter var: A Dylan variable name, with an optional type.
   :parameter init: An expression that returns a socket. It may refer to the variables before
     it.
   :value #rest results: The values of the body.

   The sockets are closed when the body exits, whether normally or because of an error, in the
   reverse of the order in which they were made. It's fine for the body to close them earlier.
   It works for any object that has a ``close`` method, including :class:`<socket-stream>`.

.. generic-function:: accept

   Waits for a client to connect to a server socket.

   :signature: accept *server* #key *timeout* => *socket* *peer-address* *peer-port*
   :parameter server: An instance of :class:`<tcp-server-socket>` or
     :class:`<unix-server-socket>`.
   :parameter #key timeout: A :const:`<timeout>`. The default is the server's
     :func:`socket-timeout`.
   :value socket: A connected :class:`<client-socket>`. It has no timeout; it does not inherit
     the server's.
   :value peer-address: The client's :class:`<socket-address>`.
   :value peer-port: The client's port, an integer.
   :conditions: :class:`<socket-timeout-error>` if no client connects in time.

.. generic-function:: socket-address

   Returns the address with which a socket was made.

   :signature: socket-address *socket* => *address*
   :parameter socket: An instance of :class:`<socket>`.
   :value address: An instance of :class:`<socket-address>`.

   For a client socket this is the server's address, and for a socket returned by
   :gf:`accept` it is the client's. Use :gf:`host-and-port` for the socket's own address.

.. generic-function:: socket-port

   Returns the port that goes with :gf:`socket-address`.

   :signature: socket-port *socket* => *port*
   :parameter socket: A TCP or UDP socket. Unix domain sockets have no port.
   :value port: An integer from 0 to 65535.

   If a server socket was made with port 0, this is the port that the OS chose.

.. generic-function:: host-and-port

   Returns the local address and port to which a socket is bound.

   :signature: host-and-port *socket* => *address* *port*
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :value address: An instance of :class:`<socket-address>`.
   :value port: An integer. It is 0 for unix domain sockets.

.. function:: socket-descriptor

   Returns the integer that identifies the socket to the OS.

   :signature: socket-descriptor *socket* #key *error?* => *descriptor*
   :parameter socket: An instance of :class:`<socket>`.
   :parameter #key error?: What to do if the socket is closed. If true, the default, signal
     :class:`<socket-error>`, otherwise return :drm:`#f`.
   :value descriptor: An integer or :drm:`#f`.

TCP sockets
-----------

.. class:: <tcp-client-socket>
   :abstract:
   :instantiable:

   A TCP connection. Making one connects to the server.

   :superclasses: :class:`<client-socket>`

   :keyword required address: The server's IP address or host name. If a host name has more
     than one address they are tried in order until one works.
   :keyword required port: The server's port.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever. This includes the time to connect. If
     there is more than one address to try, each gets an equal share of the time that
     remains.

   :conditions: If no address works, the error for the last one:
     :class:`<connection-refused-error>` if there is no server at the address,
     :class:`<socket-timeout-error>` if connecting takes too long, and
     :class:`<host-not-found-error>` if the host name is unknown.

.. class:: <tcp-server-socket>
   :abstract:
   :instantiable:

   Listens for TCP connections. Call :gf:`accept` to receive them.

   :superclasses: :class:`<server-socket>`

   :keyword required address: The local address to listen on. Use ``"0.0.0.0"`` for all IPv4
     addresses or ``"::"`` for all IPv6 addresses.
   :keyword required port: The port to listen on, or 0 to have the OS choose one. See
     :gf:`socket-port`.
   :keyword backlog: The maximum number of connections waiting to be accepted. The
     default is ``$somaxconn``, which depends on the OS.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever.

   :conditions: :class:`<address-in-use-error>` if another socket is using the address and
     port.

UDP sockets
-----------

UDP sends datagrams, each of which is received as a unit. They may be lost, repeated, or
reordered.

.. code-block:: dylan

   // Receive a datagram and send it back.
   let (nbytes, address, port) = receive-bytes(server);
   let buffer = server.socket-input-buffer;
   send-bytes(server, buffer.buffer-data,
              start: buffer.buffer-bpos, end: buffer.buffer-epos,
              address: address, port: port);
   buffer.buffer-bpos := buffer.buffer-epos;

.. class:: <udp-client-socket>

   Sends datagrams to one address, and receives datagrams from it.

   :superclasses: :class:`<client-socket>`

   :keyword required address: The server's IP address or host name.
   :keyword required port: The server's port.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever.

   Making one doesn't contact the server, so it succeeds even if there isn't one.

.. class:: <udp-server-socket>

   Receives datagrams from any address. :gf:`receive-bytes` receives one datagram and also
   returns the sender's address and port. Pass them to :gf:`send-bytes` to reply. There are
   no connections, so :gf:`accept` is not used.

   :superclasses: :class:`<server-socket>`

   :keyword required address: The local address on which to receive.
   :keyword required port: The local port, or 0 to have the OS choose one. See
     :gf:`socket-port`.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever.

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

:gf:`accept`, :gf:`send-bytes`, :gf:`receive-bytes`, timeouts, and :class:`<socket-stream>` work
as they do for TCP sockets. Where a function returns a port, it is 0. The address of a
socket that isn't bound to a pathname, which includes most clients, has an
:gf:`address-string` of ``""``.

Closing a socket deletes the file it created. If a server is killed its file is left
behind, and the next attempt to use the same address signals
:class:`<address-in-use-error>`. To have such a file deleted, use ``remove-stale-file?:``.

.. class:: <unix-server-socket>

   Listens for connections on a pathname.

   :superclasses: :class:`<server-socket>`

   :keyword required address: The pathname to create.
   :keyword backlog: The maximum number of connections waiting to be accepted. The
     default is ``$somaxconn``, which depends on the OS.
   :keyword remove-stale-file?: If true, and the pathname is a socket file that no socket is
     using any more, delete it and try again. A file that isn't a socket, or that belongs
     to a running server, is not deleted. The default is :drm:`#f`, because if two servers
     start at the same moment one could delete the other's new file.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever.

.. class:: <unix-client-socket>

   A connection to a :class:`<unix-server-socket>`. Also returned by :gf:`accept`.

   :superclasses: :class:`<client-socket>`

   :keyword required address: The pathname of the server.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever. This includes the time to connect.

   If the server has too many connections waiting to be accepted, connecting waits on Linux,
   but on macOS it signals :class:`<connection-refused-error>`, as it does if there is no
   server.

.. class:: <unix-datagram-server-socket>

   Receives datagrams sent to a pathname. :gf:`receive-bytes` receives one datagram and also
   returns the sender's address. Pass that address to :gf:`send-bytes` to reply.

   :superclasses: :class:`<server-socket>`

   :keyword required address: The pathname to create.
   :keyword remove-stale-file?: As for :class:`<unix-server-socket>`.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever.

.. class:: <unix-datagram-client-socket>

   Sends datagrams to a :class:`<unix-datagram-server-socket>`. Unlike UDP datagrams they
   are not lost or reordered. If the server doesn't keep up, sending waits.

   :superclasses: :class:`<client-socket>`

   :keyword required address: The pathname of the server.
   :keyword local-address: A pathname to create for this socket. It is needed to receive
     replies, and must be different for each client.
   :keyword remove-stale-file?: As for :class:`<unix-server-socket>`, but applies to
     ``local-address:``.
   :keyword timeout: The initial :func:`socket-timeout` in seconds. The default is
     :drm:`#f`, which means to wait forever.

Sending and receiving
---------------------

These functions are named "send" and "receive" to avoid conflicts with the functions that
read and write streams.

Received data goes into the socket's input buffer. ``receive-byte``, ``receive-line``, and
``receive-line-bounds`` take data from the buffer, and only wait for more if they need it.
``receive-bytes`` is different: it always gets more data from the OS and adds it to the
buffer. It's up to the caller to consume the data, as described under
:class:`<socket-buffer>`.

.. generic-function:: send-bytes
   :open:

   Sends all of the given bytes.

   :signature: send-bytes *socket* *bytes* #key *start* *end* *address* *port* *timeout* *flags* => ()
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :parameter bytes: An instance of :const:`<bytes>`.
   :parameter #key start: The index of the first byte to send. The default is 0.
   :parameter #key end: The index after the last byte to send. The default is the size of
     *bytes*.
   :parameter #key address: The :class:`<socket-address>` to send to. This is for datagram
     server sockets. Client sockets already have a destination.
   :parameter #key port: The port to send to, if *address* is an IP address.
   :parameter #key timeout: A :const:`<timeout>`. The default is the socket's
     :func:`socket-timeout`, or :drm:`#f` for a descriptor.
   :parameter #key flags: A ``logior`` of the constants described under `Flags`_. The default
     is 0.
   :conditions: :class:`<socket-timeout-error>` if the bytes can't all be sent in time, in
     which case some of them may have been sent. :class:`<connection-reset-error>` if the peer
     has closed the connection. :func:`socket-error-bytes-sent` returns how many bytes were
     sent before the error.

   Returning means that the OS has accepted the data, not that the peer has received it.

.. generic-function:: receive-bytes
   :open:

   Receives data and adds it to the end of the input buffer.

   :signature: receive-bytes *socket* #key *count* *buffer* *timeout* *flags* => *nbytes* *peer-address* *peer-port*
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :parameter #key count: The number of bytes to receive. By default this returns as soon as
     any data arrives. For a datagram server socket this is instead the minimum amount of
     space to have in the buffer. If a datagram is larger than the space in the buffer the
     rest of it is lost.
   :parameter #key buffer: The :class:`<socket-buffer>` to use. It is required for a
     descriptor, and not allowed for a :class:`<socket>`, which has its own.
   :parameter #key timeout: A :const:`<timeout>`. The default is the socket's
     :func:`socket-timeout`, or :drm:`#f` for a descriptor.
   :parameter #key flags: A ``logior`` of the constants described under `Flags`_. The default
     is 0.
   :value nbytes: The number of bytes received by this call. For a connection, 0 means end of
     input: the peer closed the connection or shut down its output. It is less than *count*
     only if end of input was reached or :const:`$msg-peek` was used.
   :value peer-address: For a datagram server socket, the sender's
     :class:`<socket-address>`. Otherwise :drm:`#f`.
   :value peer-port: For a datagram server socket, the sender's port. Otherwise :drm:`#f`.
   :conditions: :class:`<socket-timeout-error>` if the data doesn't arrive in time. Any data
     that did arrive is in the buffer. :class:`<socket-error>` if the buffer would have to
     grow larger than 64 KB.

.. generic-function:: receive-byte
   :open:

   Returns the next byte from the input buffer if it has any data.

   :signature: receive-byte *socket* #key *timeout* => *byte*
   :parameter socket: An instance of :class:`<socket>`.
   :parameter #key timeout: A :const:`<timeout>`. The default is the socket's
     :func:`socket-timeout`.
   :value byte: An integer from 0 to 255, or :drm:`#f` at end of input.
   :conditions: :class:`<socket-timeout-error>` if no data arrives in time.

.. generic-function:: receive-line
   :open:

   Returns the next line, excluding any ``\r`` or ``\n`` characters based on what *eol-rule* was
   used.

   :signature: receive-line *socket* #key *eol-rule* *timeout* => *line* *newline?*
   :parameter socket: An instance of :class:`<socket>`.
   :parameter #key eol-rule: What ends a line: :const:`$crlf-or-lf` (the default),
     :const:`$crlf-only`, or :const:`$lf-only`.
   :parameter #key timeout: A :const:`<timeout>` for receiving the whole line. The default is
     the socket's :func:`socket-timeout`.
   :value line: A new string that contains the line without its line ending.
   :value newline?: :drm:`#t` if the line had a line ending, or :drm:`#f` if it was ended by the end
     of input. At end of input the result is ``""`` and :drm:`#f`.
   :conditions: :class:`<socket-timeout-error>` if the whole line doesn't arrive in time. The
     part that did arrive stays in the input buffer, so it's possible to try again.
     :class:`<socket-error>` if the line is too long for the input buffer, which can't grow
     larger than 64 KB.

.. generic-function:: receive-line-bounds
   :open:

   Like :gf:`receive-line`, but returns the location of the line in the input buffer rather
   than copying it. The location excludes any ``\r`` or ``\n`` characters based on what
   *eol-rule* was used.

   :signature: receive-line-bounds *socket* #key *eol-rule* *timeout* => *data* *bpos* *epos* *newline?*
   :parameter socket: An instance of :class:`<socket>`.
   :parameter #key eol-rule: As for :gf:`receive-line`.
   :parameter #key timeout: As for :gf:`receive-line`.
   :value data: The input buffer's :gf:`buffer-data`, a ``<byte-vector>``.
   :value bpos: The index in *data* of the start of the line.
   :value epos: The index in *data* of the end of the line, not including the line ending.
   :value newline?: As for :gf:`receive-line`.
   :conditions: As for :gf:`receive-line`.

   Use the data before doing anything else that receives from the socket, because that may
   overwrite it. The line has already been consumed: the next call returns the next line.

.. constant:: $crlf-or-lf

   An ``eol-rule:`` argument that means that a line ends with either CRLF or LF.

.. constant:: $crlf-only

   An ``eol-rule:`` argument that means that a line ends with CRLF. An LF without a CR before
   it is part of the line.

.. constant:: $lf-only

   An ``eol-rule:`` argument that means that a line ends with LF. A CR before it is part of the
   line. Note that this rule means lines ending in ``\r\n`` will contain a trailing ``\r``
   character.

.. generic-function:: shutdown
   :open:

   Shuts down one or both directions of a connection without closing the socket.

   :signature: shutdown *socket* *direction* => ()
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :parameter direction: ``#"output"`` to send end of input to the peer, ``#"input"`` to stop
     receiving, or ``#"both"``.
   :conditions: :class:`<socket-error>` if the socket isn't connected.

   Use ``#"output"`` to tell the peer that a request is complete when you still need to receive
   the response. The socket must still be closed afterward.

.. type:: <bytes>

   The types of data that :gf:`send-bytes` accepts.

   :equivalent: ``type-union(<byte-vector>, <byte-string>, <buffer>)``

   ``<buffer>`` is the class that streams use for their buffers.

Flags
~~~~~

These are for the ``flags:`` argument to :gf:`send-bytes` and :gf:`receive-bytes`. They are rarely
needed. A method that you write for your own subclass of :class:`<socket>` need not accept
``flags:``.

.. constant:: $msg-peek

   ``MSG_PEEK``. Receive data without removing it from the OS's receive buffer, so that it will
   be received again. It is still added to the input buffer. To avoid having it there twice,
   set :gf:`buffer-epos` back to its earlier value after looking at the data.

.. constant:: $msg-oob

   ``MSG_OOB``. Send or receive urgent ("out-of-band") data. TCP supports only one byte of it at
   a time: the last byte that was sent with this flag. See also :const:`$so-oobinline`.

.. constant:: $msg-waitall

   ``MSG_WAITALL``. Receive all the data that was requested. It has no effect on a
   :class:`<socket>`, only on a descriptor that is in blocking mode. Use ``count:`` instead.

.. constant:: $msg-dontroute

   ``MSG_DONTROUTE``. Send only to hosts on a directly connected network. See also
   :const:`$so-dontroute`.

.. constant:: $msg-eor

   ``MSG_EOR``. Marks the end of a record. TCP and UDP sockets don't have records, and on macOS
   and FreeBSD it is an error to use this with TCP.

Input buffers
~~~~~~~~~~~~~

.. class:: <socket-buffer>
   :primary:

   Holds data that was received but not yet consumed.

   :superclasses: ``<object>``

   :keyword data: The ``<byte-vector>`` in which to store the data. The default is a new one
     with room for 4096 bytes. It is replaced by a larger one if necessary.

   The unconsumed data is the part of :gf:`buffer-data` from :gf:`buffer-bpos` up to but not
   including :gf:`buffer-epos`. To consume data, advance ``buffer-bpos``. For example, this
   receives some data and consumes all of it:

   .. code-block:: dylan

      receive-bytes(sock);
      let buffer = sock.socket-input-buffer;
      process-data(buffer.buffer-data, buffer.buffer-bpos, buffer.buffer-epos);
      buffer.buffer-bpos := buffer.buffer-epos;

   Receiving more data may move the unconsumed data or replace the vector, so get all three
   values again afterward.

.. generic-function:: socket-input-buffer

   Returns a socket's input buffer.

   :signature: socket-input-buffer *socket* => *buffer*
   :parameter socket: An instance of :class:`<socket>`.
   :value buffer: An instance of :class:`<socket-buffer>`.

.. generic-function:: buffer-data

   Returns the vector that holds a buffer's data.

   :signature: buffer-data *buffer* => *data*
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :value data: An instance of ``<byte-vector>``.

.. generic-function:: buffer-data-setter

   Replaces the vector that holds a buffer's data. The caller must also set
   :gf:`buffer-bpos` and :gf:`buffer-epos` if they don't suit the new vector.

   :signature: buffer-data-setter *data* *buffer* => *data*
   :parameter data: An instance of ``<byte-vector>``.
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :value data: The first argument.

.. generic-function:: buffer-bpos

   Returns the index of the first unconsumed byte.

   :signature: buffer-bpos *buffer* => *index*
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :value index: An integer.

.. generic-function:: buffer-bpos-setter

   Sets the index of the first unconsumed byte, usually to consume the bytes before it.

   :signature: buffer-bpos-setter *index* *buffer* => *index*
   :parameter index: An integer that is not greater than :gf:`buffer-epos`.
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :value index: The first argument.

.. generic-function:: buffer-epos

   Returns the index after the last unconsumed byte, which is where received data is added.

   :signature: buffer-epos *buffer* => *index*
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :value index: An integer.

.. generic-function:: buffer-epos-setter

   Sets the index after the last unconsumed byte. This is needed to add data to the buffer, for
   example in a :gf:`receive-bytes` method for your own subclass of :class:`<socket>`.

   :signature: buffer-epos-setter *index* *buffer* => *index*
   :parameter index: An integer that is not greater than the size of :gf:`buffer-data`.
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :value index: The first argument.

Timeouts
--------

Every operation that waits for the network can have a timeout. It applies to the whole call.
For example, :gf:`receive-line` must receive the whole line before the timeout expires. When
it expires :class:`<socket-timeout-error>` is signalled. The socket can still be used.

.. type:: <timeout>

   A number of seconds, not necessarily an integer, or :drm:`#f` to wait forever. 0 means don't
   wait: the operation times out unless it can be done immediately. A negative number is an
   error.

   :equivalent: ``false-or(<real>)``

.. function:: socket-timeout

   Returns the timeout for operations on a socket that aren't given a ``timeout:`` argument.

   :signature: socket-timeout *socket* => *timeout*
   :parameter socket: An instance of :class:`<socket>`.
   :value timeout: A :const:`<timeout>`. It is :drm:`#f` unless it was set with the ``timeout:``
     init keyword or :func:`socket-timeout-setter`.

.. function:: socket-timeout-setter

   Sets the timeout for operations on a socket that aren't given a ``timeout:`` argument.

   :signature: socket-timeout-setter *timeout* *socket* => *timeout*
   :parameter timeout: A :const:`<timeout>`.
   :parameter socket: An instance of :class:`<socket>`.
   :value timeout: The first argument.
   :conditions: :class:`<socket-error>` if *timeout* is negative.

.. generic-function:: wait-for-socket
   :open:

   Waits until a socket is ready for input or output.

   :signature: wait-for-socket *socket* #key *input?* *output?* *timeout* => *input-ready?* *output-ready?*
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :parameter #key input?: Whether to wait for input. The default is :drm:`#t`.
   :parameter #key output?: Whether to wait until output is possible. The default is :drm:`#f`.
   :parameter #key timeout: A :const:`<timeout>`. The default is :drm:`#f`, even if the socket has
     a :func:`socket-timeout`.
   :value input-ready?: :drm:`#t` if receiving won't wait. That includes when it would report end
     of input or an error, and when there is data in the socket's input buffer. For a server
     socket it means that :gf:`accept` won't wait.
   :value output-ready?: :drm:`#t` if sending can make progress without waiting.
   :conditions: :class:`<socket-error>` if *input?* and *output?* are both false.

   If the timeout expires both values are :drm:`#f`. No error is signalled.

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
     input. The default is :drm:`#t`. Use :drm:`#f` if one thread reads from the stream while
     another writes to it.

   Output is sent when the buffer fills, when ``force-output`` or ``close`` is called, and
   before waiting for input. Making a stream for a TCP socket turns on the socket's
   :const:`$tcp-nodelay` option, so that output is then sent without delay.

   Closing the stream sends any buffered output and closes the socket. With ``abort?: #t``
   the buffered output is discarded instead.

   Network errors are signalled as instances of :class:`<socket-error>`. The socket's
   :func:`socket-timeout` applies each time the stream receives or sends data, not to a stream
   operation as a whole. If an error interrupts an operation, data it had already read
   from the stream is lost, and the output that was being sent is discarded. Use
   :gf:`receive-line` if you need to retry reading a line after a timeout.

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

Addresses
---------

Wherever a socket needs an address a string may be used. It is converted with
``as(<socket-address>, string)``.

.. class:: <socket-address>
   :abstract:
   :instantiable:

   The superclass of all addresses. An address does not include a port.

   :superclasses: ``<object>``

   :keyword required string: The text of the address, which determines the class of the
     result:

     * If it contains a colon, :class:`<ipv6-address>`.
     * If it contains a slash or backslash, :class:`<unix-address>`.
     * If it contains only digits and periods, :class:`<ipv4-address>`.
     * Otherwise it is a host name and the result is a :class:`<host>`.

   ``as(<string>, address)`` converts an address back to a string, including the zone of an
   IPv6 address.

.. class:: <ip-address>
   :abstract:
   :instantiable:

   The superclass of IP addresses.

   :superclasses: :class:`<socket-address>`

   :keyword required string: The text of an IPv4 or IPv6 address.

   :conditions: :class:`<invalid-ip-address>` if the text doesn't look like an IP address. For
     example, it is a host name.

.. class:: <ipv4-address>

   An IPv4 address, such as ``"127.0.0.1"``.

   :superclasses: :class:`<ip-address>`

   :keyword required string: The text of the address. It isn't checked until the address is
     used, when :class:`<invalid-ip-address>` is signalled if it isn't valid.

.. class:: <ipv6-address>

   An IPv6 address, such as ``"::1"``.

   :superclasses: :class:`<ip-address>`

   :keyword required string: The text of the address. It may include a zone, as in
     ``"fe80::1%eth0"``. It isn't checked until the address is used, when
     :class:`<invalid-ip-address>` is signalled if it isn't valid.
   :keyword zone: The zone, a string such as ``"eth0"``, or :drm:`#f`, the default. This is
     another way to supply it. See :gf:`address-zone`.

.. class:: <unix-address>

   The address of a unix domain socket, which is the pathname of a file.

   :superclasses: :class:`<socket-address>`

   :keyword required string: The pathname. On Linux it may instead be an "abstract" address,
     which starts with a NUL character and doesn't refer to a file.

   ``as(<unix-address>, locator)`` converts a ``<file-locator>`` to an address.

.. class:: <host>

   A host name and its IP addresses. Making one looks up the name, unless the addresses are
   supplied.

   :superclasses: :class:`<socket-address>`

   :keyword name: The host name. Either ``name:`` or ``string:`` is required. They mean the
     same thing.
   :keyword string: The host name.
   :keyword addresses: A sequence of addresses, each of them a :class:`<socket-address>` or a
     string. The default is to call :gf:`resolve-host`.

   :conditions: :class:`<host-not-found-error>` if the name is unknown.

   When a host is used as the address of a TCP or UDP client socket, its addresses are tried in
   order until one works. A server socket uses only the first.

.. generic-function:: host-name

   Returns the name of a host.

   :signature: host-name *host* => *name*
   :parameter host: An instance of :class:`<host>`.
   :value name: An instance of ``<string>``.

.. generic-function:: host-addresses

   Returns the addresses of a host.

   :signature: host-addresses *host* => *addresses*
   :parameter host: An instance of :class:`<host>`.
   :value addresses: A sequence of :class:`<socket-address>`. It is never empty.

.. generic-function:: resolve-host

   Looks up the IP addresses of a host name.

   :signature: resolve-host *name* => *addresses*
   :parameter name: An instance of ``<string>``. If it is the text of an IP address the result
     is that address, without looking anything up.
   :value addresses: A sequence of :class:`<ip-address>`, without duplicates.
   :conditions: :class:`<host-not-found-error>` if the name is unknown, or
     :class:`<address-lookup-error>` if the lookup fails for some other reason.

.. generic-function:: address-string

   Returns the text of an address.

   :signature: address-string *address* => *string*
   :parameter address: An instance of :class:`<socket-address>`.
   :value string: The IP address (without its zone), host name, or pathname.

.. generic-function:: address-zone

   Returns the zone of an IPv6 address, which says to which network interface a link-local
   address belongs.

   :signature: address-zone *address* => *zone*
   :parameter address: An instance of :class:`<ipv6-address>`.
   :value zone: An instance of ``<string>``, or :drm:`#f`.

   A zone is the name of an interface, such as ``"eth0"``, or its number, such as ``"2"``. A
   link-local address (one that starts with ``fe80:``) can't be used without one. Using an
   address with a zone that doesn't exist signals :class:`<socket-error>`. Link-local
   addresses that this library returns have the zone that the OS reported.

.. function:: address-family

   Returns the constant that identifies the type of an address to the OS.

   :signature: address-family *address* => *family*
   :parameter address: An instance of :class:`<socket-address>`. For a :class:`<host>`, its
     first address is used.
   :value family: An integer: the value of ``$af-inet``, ``$af-inet6``, or ``$af-unix``, which
     are exported from the ``posix-sockets`` module.

.. generic-function:: address-equal?

   Returns whether two addresses are the same.

   :signature: address-equal? *address1* *address2* => *equal?*
   :parameter address1: An instance of :class:`<socket-address>`.
   :parameter address2: An instance of :class:`<socket-address>`.
   :value equal?: An instance of ``<boolean>``. Addresses of different classes are never equal.
     Hosts are equal if they have the same name and the same addresses in any order.

   IPv6 addresses are equal if they are the same address, even if they are written differently,
   such as ``"::1"`` and ``"0:0:0:0:0:0:0:1"``. Zones are compared as text, so an interface's
   name isn't equal to its number.

.. generic-function:: wildcard-address?

   Returns whether an address is ``"0.0.0.0"`` or ``"::"`` (however it is written), which mean all of the machine's
   addresses when used for a server socket.

   :signature: wildcard-address? *address* => *wildcard?*
   :parameter address: An instance of :class:`<socket-address>`.
   :value wildcard?: An instance of ``<boolean>``.

.. generic-function:: host-port-string

   Returns an address and port in the form usually used to display them.

   :signature: host-port-string *address* *port* => *string*
   :parameter address: An instance of :class:`<socket-address>`, or a :class:`<socket>`, whose
     :gf:`socket-address` is used.
   :parameter port: An integer. It is ignored for a :class:`<unix-address>`.
   :value string: For example ``"127.0.0.1:80"``, ``"[::1]:80"``, ``"example.com:80"``, or
     ``"[/tmp/my.sock]"``.

Errors
------

.. class:: <socket-error>

   The superclass of the errors signalled by this library. It is signalled directly for errors
   that don't have a class of their own.

   :superclasses: ``<simple-error>``

   :keyword errno: The value for :gf:`socket-error-errno`. The default is :drm:`#f`.
   :keyword bytes-sent: The value for :func:`socket-error-bytes-sent`. The default is :drm:`#f`.
     This is for :gf:`send-bytes` methods for your own subclasses of :class:`<socket>`.

.. generic-function:: socket-error-errno

   Returns the C ``errno`` value that goes with an error.

   :signature: socket-error-errno *error* => *errno*
   :parameter error: An instance of :class:`<socket-error>`.
   :value errno: An integer, or :drm:`#f` if the error didn't come from a system call. The values
     differ between operating systems.

.. function:: socket-error-bytes-sent

   Returns the number of bytes that :gf:`send-bytes` had sent before it signalled an error.

   :signature: socket-error-bytes-sent *error* => *nbytes*
   :parameter error: An instance of :class:`<socket-error>`.
   :value nbytes: An integer, or :drm:`#f` if the error wasn't signalled by :gf:`send-bytes`.

   After a :class:`<socket-timeout-error>` this makes it possible to send the rest of the data
   later, by adding the value to the ``start:`` argument. "Sent" means that the OS accepted the
   data, not that the peer received it. For a :class:`<socket-stream>` the value only counts
   data from the stream's last buffer.

.. class:: <address-in-use-error>

   Another socket is already using the address that a server socket was given. For unix domain
   sockets, the file already exists.

   :superclasses: :class:`<socket-error>`

.. class:: <connection-refused-error>

   Nothing is listening at the address.

   :superclasses: :class:`<socket-error>`

.. class:: <connection-reset-error>

   The peer closed the connection, or it was shut down, before the data was sent or received.

   :superclasses: :class:`<socket-error>`

.. class:: <socket-timeout-error>

   The timeout expired, or the OS gave up on the connection. See `Timeouts`_.

   :superclasses: :class:`<socket-error>`

.. class:: <invalid-ip-address>

   The text of an IP address isn't valid.

   :superclasses: :class:`<socket-error>`

.. class:: <address-lookup-error>

   Looking up a host name failed.

   :superclasses: :class:`<socket-error>`

   :keyword required status: The value for :gf:`address-lookup-error-status`.

.. generic-function:: address-lookup-error-status

   Returns the error code from the C function ``getaddrinfo``, which does not use ``errno``.

   :signature: address-lookup-error-status *error* => *status*
   :parameter error: An instance of :class:`<address-lookup-error>`.
   :value status: An integer, the value of one of the ``EAI_`` constants in C. The values
     differ between operating systems.

.. class:: <host-not-found-error>

   The host name is unknown.

   :superclasses: :class:`<address-lookup-error>`

Socket options
--------------

.. code-block:: dylan

   socket-option(sock, $so-keepalive) := 1;

.. generic-function:: socket-option

   Returns the value of a socket option.

   :signature: socket-option *socket* *option* => *value*
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :parameter option: One of the constants below.
   :value value: An integer, unless the description of the option says otherwise.
   :conditions: :class:`<socket-error>` if the platform doesn't have the option, or it doesn't
     apply to this type of socket.

.. generic-function:: socket-option-setter

   Sets the value of a socket option.

   :signature: socket-option-setter *value* *socket* *option* => *value*
   :parameter value: An integer, unless the description of the option says otherwise.
   :parameter socket: An instance of :class:`<socket>`, or a socket descriptor.
   :parameter option: One of the constants below.
   :value value: The first argument.
   :conditions: :class:`<socket-error>` if the platform doesn't have the option, it is
     read-only, it doesn't apply to this type of socket, or the value isn't valid.

For an option that is either on or off, use 1 to turn it on and 0 to turn it off. When getting
its value any integer other than 0 means that it is on; it isn't always 1.

Options for all sockets
~~~~~~~~~~~~~~~~~~~~~~~

.. constant:: $so-acceptconn

   ``SO_ACCEPTCONN``. Whether the socket is listening for connections. Read-only. Linux and
   FreeBSD only.

.. constant:: $so-broadcast

   ``SO_BROADCAST``. Whether a UDP socket may send to a broadcast address.

.. constant:: $so-debug

   ``SO_DEBUG``. Whether the OS records debugging information. Turning it on needs special
   permission on Linux.

.. constant:: $so-dontroute

   ``SO_DONTROUTE``. Whether to send only to hosts on a directly connected network, without
   using a gateway.

.. constant:: $so-error

   ``SO_ERROR``. The ``errno`` value of an error that hasn't been reported yet, or 0. Getting
   the value resets it to 0. Read-only.

.. constant:: $so-keepalive

   ``SO_KEEPALIVE``. Whether to check that the peer is still there when a TCP connection is
   idle. See also :const:`$tcp-keepidle`, :const:`$tcp-keepintvl`, and :const:`$tcp-keepcnt`.

.. constant:: $so-linger

   ``SO_LINGER``. How long closing the socket waits for data to be sent, or :drm:`#f`, the
   default, to not wait and send the data in the background. If it is 0, closing a TCP socket
   discards the data and resets the connection. The unit is seconds, except on macOS, where it
   is hundredths of a second. See :const:`$so-linger-sec`.

.. constant:: $so-linger-sec

   ``SO_LINGER_SEC``. The same as :const:`$so-linger` but always in seconds. macOS only.

.. constant:: $so-oobinline

   ``SO_OOBINLINE``. Whether to receive urgent ("out-of-band") data along with other data.

.. constant:: $so-rcvbuf

   ``SO_RCVBUF``. The size in bytes of the OS's receive buffer. The OS may adjust the value.
   For example, Linux doubles it.

.. constant:: $so-rcvlowat

   ``SO_RCVLOWAT``. The number of bytes that must arrive before the socket is ready for input.

.. constant:: $so-rcvtimeo

   ``SO_RCVTIMEO``. The OS's timeout for receiving, in seconds, or :drm:`#f` for none. It need not
   be an integer. This has no effect on a :class:`<socket>`, only on a descriptor that is in
   blocking mode. Use :func:`socket-timeout` instead.

.. constant:: $so-reuseaddr

   ``SO_REUSEADDR``. Whether a server may use an address and port that a closed connection
   used recently. :class:`<tcp-server-socket>` turns this on, so that a server can be
   restarted without waiting for the OS to forget its old connections.

.. constant:: $so-sndbuf

   ``SO_SNDBUF``. The size in bytes of the OS's send buffer. The OS may adjust the value. For
   example, Linux doubles it.

.. constant:: $so-sndlowat

   ``SO_SNDLOWAT``. The number of bytes of free space there must be in the OS's send buffer
   for the socket to be ready for output. It can't be set on Linux.

.. constant:: $so-sndtimeo

   ``SO_SNDTIMEO``. The OS's timeout for sending. See :const:`$so-rcvtimeo`, which has the same
   type of value and the same limitation.

.. constant:: $so-type

   ``SO_TYPE``. The type of socket: the value of ``$sock-stream`` or ``$sock-dgram``, which are
   exported from the ``posix-sockets`` module. Read-only.

Options for TCP sockets
~~~~~~~~~~~~~~~~~~~~~~~

.. constant:: $tcp-nodelay

   ``TCP_NODELAY``. Whether to send small amounts of data immediately rather than waiting to
   combine them with later data. :class:`<socket-stream>` turns this on.

.. constant:: $tcp-maxseg

   ``TCP_MAXSEG``. The maximum number of bytes of data in a TCP segment.

.. constant:: $tcp-keepidle

   ``TCP_KEEPIDLE``. How many seconds a connection must be idle before :const:`$so-keepalive`
   starts checking it. On macOS this is the same as :const:`$tcp-keepalive`.

.. constant:: $tcp-keepintvl

   ``TCP_KEEPINTVL``. The number of seconds between checks.

.. constant:: $tcp-keepcnt

   ``TCP_KEEPCNT``. How many checks may go unanswered before the connection is closed.

.. constant:: $tcp-fastopen

   ``TCP_FASTOPEN``. Lets clients that have connected before send data along with the
   connection request. Set it on a server socket. On macOS the value is 1 or 0, and it can only
   be used on a server socket. On Linux the value is the maximum number of such requests
   waiting to complete the connection. On FreeBSD it's an error to set it unless the
   administrator has enabled it with the ``net.inet.tcp.fastopen`` settings.

.. constant:: $tcp-notsent-lowat

   ``TCP_NOTSENT_LOWAT``. The socket isn't ready for output while this many bytes are waiting
   to be sent. Linux and macOS only.

.. constant:: $tcp-nopush

   ``TCP_NOPUSH``. Whether to wait for enough data to fill a segment before sending. macOS and
   FreeBSD only.

.. constant:: $tcp-noopt

   ``TCP_NOOPT``. Whether to avoid using TCP options in the connection. macOS and FreeBSD only.

.. constant:: $tcp-keepalive

   ``TCP_KEEPALIVE``. The macOS name for :const:`$tcp-keepidle`, which works on all platforms.
   macOS only.

.. constant:: $tcp-connectiontimeout

   ``TCP_CONNECTIONTIMEOUT``. The OS's timeout for connecting, in seconds. The ``timeout:``
   init keyword works on all platforms. macOS only.

.. constant:: $tcp-connection-info

   ``TCP_CONNECTION_INFO``. In C this is a structure that describes the connection.
   :gf:`socket-option` returns only its first four bytes, as an integer, so it isn't useful
   here. It can't be set. macOS only.

.. constant:: $tcp-enable-ecn

   ``TCP_ENABLE_ECN``. Whether to use Explicit Congestion Notification. macOS only.

.. constant:: $tcp-sendmoreacks

   ``TCP_SENDMOREACKS``. Whether to acknowledge every other packet. macOS only.

.. constant:: $tcp-rxt

   ``TCP_RXT_CONNDROPTIME``. For how many seconds to retransmit data before dropping the
   connection. macOS only.

.. constant:: $tcp-rxt-findrop

   ``TCP_RXT_FINDROP``. Whether to drop the connection after retransmitting the final packet
   three times. macOS only.

.. constant:: $persist-timeout

   ``PERSIST_TIMEOUT``. For how many seconds to keep a connection open when the peer has no
   room to receive data. macOS only.

Options for UDP sockets
~~~~~~~~~~~~~~~~~~~~~~~

.. constant:: $udp-nocksum

   ``UDP_NOCKSUM``. Whether to send datagrams without a checksum. It can only be set on IPv4
   sockets. macOS only.
