The posix-sockets module
========================

.. current-library:: sockets
.. current-module:: posix-sockets

The ``posix-sockets`` module is a thin layer over the C socket functions. Most programs should
use the ``sockets`` module instead. This one is for when you need something that it doesn't
provide.

Sockets are represented by their descriptors, which are integers. You must close them with
:func:`c-close`.

.. code-block:: dylan

   let address = make(<socket-address>, string: "127.0.0.1");
   let fd = socket(address.address-family, $sock-stream, 0);
   block ()
     connect(fd, address, 7000);
     send-bytes(fd, "hello\n");
     let buffer = make(<socket-buffer>);
     receive-bytes(fd, buffer: buffer, count: 6);
   cleanup
     c-close(fd);
   end

There are two kinds of functions:

* Functions such as :func:`connect` accept and return :class:`<socket-address>` objects, retry
  if they are interrupted by a signal, and signal :class:`<socket-error>` if they fail.

* Functions whose names start with ``c-`` call the C function of the same name and do nothing
  else. See `C functions`_.

The module also exports the names in the ``sockets`` module that aren't specific to
:class:`<socket>` objects: addresses, errors, :class:`<socket-buffer>`, and these functions,
which accept a descriptor: :gf:`send-bytes`, :gf:`receive-bytes`, :gf:`shutdown`,
:gf:`wait-for-socket`, and :gf:`host-and-port`. :gf:`socket-option` also accepts a descriptor but
is only exported from the ``sockets`` module. Both modules can be used together without
conflicts.

Making connections
------------------

.. function:: socket

   Creates a socket.

   :signature: socket *address-family* *socket-type* *protocol* => *descriptor*
   :parameter address-family: One of the ``$af-`` constants. See also :func:`address-family`.
   :parameter socket-type: One of the ``$sock-`` constants.
   :parameter protocol: An integer. Use 0 for the usual protocol for the type.
   :value descriptor: An integer. The descriptor is in blocking mode.
   :conditions: :class:`<socket-error>`

.. function:: bind

   Gives a socket a local address.

   :signature: bind *descriptor* *address* *port* => ()
   :parameter descriptor: An integer.
   :parameter address: An instance of :class:`<socket-address>`. If it is a :class:`<host>` its
     first address is used.
   :parameter port: An integer, or 0 to have the OS choose one. It is ignored for a
     :class:`<unix-address>`, and may be :drm:`#f`.
   :conditions: :class:`<address-in-use-error>` and other kinds of :class:`<socket-error>`.

.. function:: listen

   Makes a socket accept connections.

   :signature: listen *descriptor* #key *backlog* => ()
   :parameter descriptor: An integer.
   :parameter #key backlog: The maximum number of connections waiting to be accepted. The
     default is :const:`$somaxconn`.
   :conditions: :class:`<socket-error>`

.. function:: posix-accept

   Waits for a client to connect to a listening socket. It isn't named ``accept`` because that
   would conflict with the ``sockets`` module's :gf:`accept`.

   :signature: posix-accept *descriptor* #key *timeout* => *peer-descriptor* *peer-address* *peer-port*
   :parameter descriptor: An integer.
   :parameter #key timeout: A :const:`<timeout>`. The default is :drm:`#f`.
   :value peer-descriptor: The descriptor of a new socket that is connected to the client.
   :value peer-address: The client's :class:`<socket-address>`.
   :value peer-port: The client's port, or 0 for a unix domain socket.
   :conditions: :class:`<socket-timeout-error>` if no client connects in time.

.. function:: connect

   Connects a socket to an address.

   :signature: connect *descriptor* *address* *port* #key *timeout* => ()
   :parameter descriptor: An integer.
   :parameter address: An instance of :class:`<socket-address>`. If it is a :class:`<host>` only
     its first address is tried. To try another, make another socket.
   :parameter port: An integer. It is ignored for a :class:`<unix-address>`, and may be :drm:`#f`.
   :parameter #key timeout: A :const:`<timeout>`. The default is :drm:`#f`.
   :conditions: :class:`<connection-refused-error>`, :class:`<socket-timeout-error>`, and other
     kinds of :class:`<socket-error>`.

   This waits for the connection even if the descriptor is in non-blocking mode.

.. function:: descriptor-nonblocking?

   Returns whether a descriptor is in non-blocking mode.

   :signature: descriptor-nonblocking? *descriptor* => *nonblocking?*
   :parameter descriptor: An integer.
   :value nonblocking?: An instance of ``<boolean>``.
   :conditions: :class:`<socket-error>`

.. function:: descriptor-nonblocking?-setter

   Puts a descriptor in non-blocking or blocking mode.

   :signature: descriptor-nonblocking?-setter *nonblocking?* *descriptor* => *nonblocking?*
   :parameter nonblocking?: An instance of ``<boolean>``.
   :parameter descriptor: An integer.
   :value nonblocking?: The first argument.
   :conditions: :class:`<socket-error>`

   In non-blocking mode the C functions fail with ``EAGAIN`` instead of waiting. The other
   functions in this module wait in either mode, unless they are given a timeout.

Constants
~~~~~~~~~

.. constant:: $af-unspec

   ``AF_UNSPEC``. No particular address family.

.. constant:: $af-unix

   ``AF_UNIX``. Unix domain sockets.

.. constant:: $af-inet

   ``AF_INET``. IPv4.

.. constant:: $af-inet6

   ``AF_INET6``. IPv6.

.. constant:: $sock-stream

   ``SOCK_STREAM``. A connection that carries a stream of bytes, such as TCP.

.. constant:: $sock-dgram

   ``SOCK_DGRAM``. Datagrams, such as UDP.

.. constant:: $sock-raw

   ``SOCK_RAW``. Direct access to a network protocol. This needs special permission.

.. constant:: $sock-seqpacket

   ``SOCK_SEQPACKET``. A connection that carries datagrams.

.. constant:: $somaxconn

   ``SOMAXCONN``. The default backlog for :func:`listen`.

Addresses
---------

.. function:: inet-pton

   Stores the bytes of an IP address in memory.

   :signature: inet-pton *address* *pointer* => ()
   :parameter address: An instance of :class:`<ip-address>`.
   :parameter pointer: A ``<c-char*>`` that points to at least 4 bytes for IPv4 or 16 for IPv6.
     The bytes are in network order.
   :conditions: :class:`<invalid-ip-address>` if the text of the address isn't valid.

.. function:: inet-ntop

   Converts the bytes of an IP address to a string.

   :signature: inet-ntop *address-family* *pointer* => *string*
   :parameter address-family: :const:`$af-inet` or :const:`$af-inet6`.
   :parameter pointer: A ``<c-char*>`` that points to the bytes, in network order.
   :value string: An instance of ``<string>``.

.. generic-function:: get-address-info

   Calls ``getaddrinfo`` to look up a host name. :gf:`resolve-host` is simpler.

   :signature: get-address-info *host* *service* #key *family-hint* *socktype-hint* *protocol-hint* *flags-hint* => *infos*
   :parameter host: A host name or the text of an IP address, or :drm:`#f` for this machine.
   :parameter service: The name of a service, a port number as a string, or :drm:`#f`. *host* and
     *service* can't both be :drm:`#f`.
   :parameter #key family-hint: Return only addresses of this family. The default is
     :const:`$af-unspec`, which means any.
   :parameter #key socktype-hint: Return only addresses for this type of socket. The default is
     0, which means any, and usually results in each address being returned more than once.
   :parameter #key protocol-hint: A protocol number. The default is 0, which means any.
   :parameter #key flags-hint: A combination of the C ``AI_`` constants. The default is 0.
   :value infos: A sequence of objects to pass to :gf:`address-info-socket-address`.
   :conditions: :class:`<address-lookup-error>`

.. generic-function:: address-info-socket-address

   Returns the address in an object returned by :gf:`get-address-info`.

   :signature: address-info-socket-address *info* => *address*
   :parameter info: An element of the sequence that :gf:`get-address-info` returns.
   :value address: An instance of :class:`<ip-address>`.

.. macro:: with-sockaddr
   :statement:

   Makes a C ``sockaddr`` structure to pass to functions such as :func:`c-bind`.

   :macrocall:
     .. parsed-literal::

        with-sockaddr (`sockaddr`, `pointer-type` = `address`, `port`)
          `body`
        end

   :parameter sockaddr: A variable that is bound to a pointer to the structure. The structure
     only exists until the body exits.
   :parameter pointer-type: A variable that is bound to the type of the pointer. The size of the
     structure is ``size-of(referenced-type(pointer-type))``.
   :parameter address: An expression that returns a :class:`<socket-address>`.
   :parameter port: An expression that returns an integer or :drm:`#f`.
   :value #rest results: The values of the body.

.. function:: sockaddr-address-and-port

   Returns the address and port in a C ``sockaddr`` structure that the OS filled in.

   :signature: sockaddr-address-and-port *storage* *length* => *address* *port*
   :parameter storage: An instance of :class:`<sockaddr-storage*>`.
   :parameter length: The length of the structure, as returned by the OS.
   :value address: An instance of :class:`<socket-address>`.
   :value port: An integer. It is 0 for a unix domain socket.
   :conditions: :class:`<socket-error>` if the address family isn't IPv4, IPv6, or Unix.

C functions
-----------

These correspond directly to C functions. See the manual page for each one. Use the ``c-ffi``
library to make the pointers that they need.

They don't signal errors. Most of them return -1 if they fail, and :func:`c-errno` then returns
the reason. Unlike the functions above they don't retry when they are interrupted by a signal,
in which case they fail with ``EINTR``.

.. function:: c-socket

   Creates a socket.

   :signature: c-socket *family* *type* *protocol* => *descriptor*
   :value descriptor: A descriptor, or -1 for an error.

.. function:: c-close

   Closes a socket.

   :signature: c-close *descriptor* => *status*
   :value status: 0, or -1 for an error.

   There is no higher-level version of this. Don't call it again if it is interrupted by a signal,
   because the descriptor has already been closed.

.. function:: c-bind

   Gives a socket a local address. See :macro:`with-sockaddr`.

   :signature: c-bind *descriptor* *sockaddr* *length* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-listen

   Makes a socket accept connections.

   :signature: c-listen *descriptor* *backlog* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-accept

   Accepts a connection, and stores the client's address in *sockaddr*.

   :signature: c-accept *descriptor* *sockaddr* *length-pointer* => *peer-descriptor*
   :value peer-descriptor: A descriptor, or -1 for an error.

   *length-pointer* is a ``<c-unsigned-int*>``. Before the call it must point to the size of the
   structure. Afterward it points to the length of the address. To get the address from the
   structure use :func:`sockaddr-address-and-port`.

.. function:: c-connect

   Connects a socket to an address.

   :signature: c-connect *descriptor* *sockaddr* *length* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-getsockname

   Stores a socket's local address in *sockaddr*. The arguments are like those of
   :func:`c-accept`.

   :signature: c-getsockname *descriptor* *sockaddr* *length-pointer* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-shutdown

   Shuts down part of a connection. *how* is :const:`$shut-rd`, :const:`$shut-wr`, or
   :const:`$shut-rdwr`.

   :signature: c-shutdown *descriptor* *how* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-send

   Sends data, possibly only part of it.

   :signature: c-send *descriptor* *data* *size* *flags* => *nbytes*
   :value nbytes: The number of bytes, or -1 for an error.

   *data* is the address of the data, a ``<machine-word>``. To get the address of the data in a
   string or vector use ``with-object-byte-storage``, from the ``byte-storage`` module of the
   ``common-dylan`` library. This also applies to the next three functions.

.. function:: c-sendto

   Sends a datagram to an address.

   :signature: c-sendto *descriptor* *data* *size* *flags* *sockaddr* *length* => *nbytes*
   :value nbytes: The number of bytes, or -1 for an error.

.. function:: c-recv

   Receives up to *size* bytes. The result is 0 at end of input.

   :signature: c-recv *descriptor* *data* *size* *flags* => *nbytes*
   :value nbytes: The number of bytes, or -1 for an error.

.. function:: c-recvfrom

   Receives a datagram, and stores the sender's address in *sockaddr*. The last two arguments
   are like those of :func:`c-accept`.

   :signature: c-recvfrom *descriptor* *data* *size* *flags* *sockaddr* *length-pointer* => *nbytes*
   :value nbytes: The number of bytes, or -1 for an error.

.. function:: c-getsockopt

   Gets the value of a socket option. The option is specified by its C value. See also
   :gf:`socket-option`.

   :signature: c-getsockopt *descriptor* *level* *option* *value-pointer* *length-pointer* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-setsockopt

   Sets the value of a socket option. See also :gf:`socket-option-setter`.

   :signature: c-setsockopt *descriptor* *level* *option* *value-pointer* *length* => *status*
   :value status: 0, or -1 for an error.

.. function:: c-poll

   Waits until at least one of several descriptors is ready.

   :signature: c-poll *pollfds* *count* *timeout* => *count*
   :value count: The number of descriptors that are ready, 0 if the timeout expired, or -1 for an error.

   *pollfds* is a :class:`<pollfd*>` that points to an array of *count* structures. *timeout* is
   in milliseconds, or -1 to wait forever. To wait for only one descriptor use
   :gf:`wait-for-socket`.

   .. code-block:: dylan

      with-stack-structure (fds :: <pollfd*>, element-count: 2)
        for (fd in vector(fd1, fd2), i from 0)
          let pfd = pointer-value-address(fds, index: i);
          pfd.pollfd-fd := fd;
          pfd.pollfd-events := $pollin;
          pfd.pollfd-revents := 0;
        end;
        c-poll(fds, 2, 1000);
        let revents = pollfd-revents(pointer-value-address(fds, index: 0));
        if (logand(revents, $pollin) ~= 0)
          // fd1 is ready for input.
        end;
      end

.. function:: c-getaddrinfo

   Looks up a host name.

   :signature: c-getaddrinfo *host* *service* *hints* *infos* => *status*
   :value status: 0, or one of the C ``EAI_`` constants for an error. See :func:`c-gai-strerror`.

   *hints* is an :class:`<addrinfo*>`. *infos* is an ``<addrinfo**>``, where a pointer to the first
   result is stored. Free the results with :func:`c-freeaddrinfo`.

.. function:: c-freeaddrinfo

   Frees all the results of :func:`c-getaddrinfo`, given a pointer to the first one.

   :signature: c-freeaddrinfo *info* => ()

.. function:: c-gai-strerror

   Returns the message for an error from :func:`c-getaddrinfo`.

   :signature: c-gai-strerror *status* => *message*
   :value message: A ``<c-string>`` that describes the error.

.. function:: c-inet-pton

   Converts the text of an IP address, a ``<c-char*>``, to bytes.

   :signature: c-inet-pton *family* *string* *pointer* => *status*
   :value status: 1 if successful, 0 if the string isn't a valid address, or -1 if the family is unknown.

.. function:: c-inet-ntop

   Converts the bytes of an IP address to text, which is stored in *buffer*.

   :signature: c-inet-ntop *family* *pointer* *buffer* *size* => *buffer*
   :value buffer: The *buffer* argument, or a null pointer for an error.

.. function:: c-htons

   Converts a 16-bit integer, such as a port, from the machine's byte order to network order.

   :signature: c-htons *n* => *n*
   :value n: An integer.

.. function:: c-ntohs

   Converts a 16-bit integer from network byte order to the machine's order.

   :signature: c-ntohs *n* => *n*
   :value n: An integer.

.. function:: c-errno

   Returns the value of ``errno``, the reason that the last C function failed.

   :signature: c-errno => *errno*
   :value errno: An integer.

   Call this immediately, because other functions may change it.

.. function:: c-clear-errno

   Sets ``errno`` to 0.

   :signature: c-clear-errno => ()

.. function:: c-strerror-r

   Stores the message for an ``errno`` value in *buffer*, a ``<byte-string>``, followed by a NUL
   character. This is the POSIX version of ``strerror_r``, even on Linux.

   :signature: c-strerror-r *errno* *buffer* *size* => *status*
   :value status: 0, or an ``errno`` value for an error.

Constants for C functions
~~~~~~~~~~~~~~~~~~~~~~~~~

.. constant:: $shut-rd

   ``SHUT_RD``. Stop receiving.

.. constant:: $shut-wr

   ``SHUT_WR``. Stop sending, and send end of input to the peer.

.. constant:: $shut-rdwr

   ``SHUT_RDWR``. Both.

.. constant:: $pollin

   ``POLLIN``. Receiving won't wait.

.. constant:: $pollpri

   ``POLLPRI``. There is urgent ("out-of-band") data.

.. constant:: $pollout

   ``POLLOUT``. Sending won't wait.

.. constant:: $pollerr

   ``POLLERR``. There is an error. This, :const:`$pollhup`, and :const:`$pollnval` are only
   returned in :gf:`pollfd-revents`, and needn't be requested.

.. constant:: $pollhup

   ``POLLHUP``. The connection was closed.

.. constant:: $pollnval

   ``POLLNVAL``. The descriptor isn't open.

C structures
~~~~~~~~~~~~

.. class:: <pollfd>

   ``struct pollfd``. An element of the array that is passed to :func:`c-poll`.

.. class:: <pollfd*>

   A pointer to a :class:`<pollfd>`.

.. generic-function:: pollfd-fd

   Returns the descriptor. Set it with ``pollfd-fd-setter``.

   :signature: pollfd-fd *pollfd* => *descriptor*
   :parameter pollfd: An instance of :class:`<pollfd*>`.
   :value descriptor: An integer.

.. generic-function:: pollfd-events

   Returns the events to wait for: a ``logior`` of the ``$poll`` constants. Set it with
   ``pollfd-events-setter``.

   :signature: pollfd-events *pollfd* => *events*
   :parameter pollfd: An instance of :class:`<pollfd*>`.
   :value events: An integer.

.. generic-function:: pollfd-revents

   Returns the events that occurred: a ``logior`` of the ``$poll`` constants. Set it with
   ``pollfd-revents-setter``.

   :signature: pollfd-revents *pollfd* => *events*
   :parameter pollfd: An instance of :class:`<pollfd*>`.
   :value events: An integer.

.. class:: <addrinfo>

   ``struct addrinfo``. It is used both for the hints and for the results of
   :func:`c-getaddrinfo`.

   Its slots are ``ai-flags``, ``ai-family``, ``ai-socktype``, ``ai-protocol``, ``ai-addrlen``,
   ``ai-addr``, ``ai-canonname``, and ``ai-next``, which have the same meaning as in C. The first
   four, which are used for hints, have setters. Clear the structure with ``clear-memory!``
   before setting them.

.. class:: <addrinfo*>

   A pointer to an :class:`<addrinfo>`.

.. class:: <addrinfo**>

   A pointer to an :class:`<addrinfo*>`.

.. class:: <sockaddr*>

   A pointer to a ``struct sockaddr``, which is an address of any type. Functions that have a
   *sockaddr* parameter also accept a :class:`<sockaddr-storage*>` or the pointer made by
   :macro:`with-sockaddr`.

.. class:: <sockaddr-storage>

   ``struct sockaddr_storage``, which is large enough for any type of address.

.. class:: <sockaddr-storage*>

   A pointer to a :class:`<sockaddr-storage>`. Use this to receive an address:

   .. code-block:: dylan

      with-stack-structure (storage :: <sockaddr-storage*>)
        with-stack-structure (length :: <c-unsigned-int*>)
          pointer-value(length) := size-of(<sockaddr-storage>);
          c-getsockname(fd, storage, length);
          sockaddr-address-and-port(storage, pointer-value(length))
        end
      end
