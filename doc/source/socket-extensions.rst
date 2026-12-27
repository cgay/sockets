The socket-extensions module
============================

.. current-library:: sockets
.. current-module:: socket-extensions

This module of the ``sockets`` library is for libraries that define their own subclasses of
:class:`<client-socket>`, as :doc:`tls-sockets` does. Such a class needs methods for
:gf:`receive-bytes`, :gf:`send-bytes`, :gf:`wait-for-socket`, :gf:`shutdown` and ``close``.

.. generic-function:: buffer-ensure-space

   Makes space at the end of a buffer for more data, by moving what's in it or making it larger.

   :signature: buffer-ensure-space *buffer* #key *count* => ()
   :parameter buffer: An instance of :class:`<socket-buffer>`.
   :parameter #key count: How many bytes are needed. The default is 1.
   :conditions: :class:`<socket-error>` if the buffer would be too large.

.. function:: close-quietly

   Closes a socket and ignores any :class:`<socket-error>`. This is for cleaning up after an earlier
   error.

   :signature: close-quietly *socket* => ()
   :parameter socket: An instance of :class:`<socket>`.

.. function:: release-descriptor

   Takes the descriptor from a socket, which is then closed as far as its other users can tell. The
   caller becomes responsible for closing the descriptor.

   :signature: release-descriptor *socket* => *descriptor*
   :parameter socket: An instance of :class:`<socket>`.
   :value descriptor: An :drm:`<integer>`.

.. function:: timeout-deadline

   Returns the time at which a timeout that starts now will end.

   :signature: timeout-deadline *timeout* => *deadline*
   :parameter timeout: A number of seconds, or :drm:`#f`.
   :value deadline: An :drm:`<integer>`, or :drm:`#f` if there is no timeout.

.. function:: deadline-timeout

   Returns the time that remains until a deadline.

   :signature: deadline-timeout *deadline* *timeout* => *remaining*
   :parameter deadline: The result of :func:`timeout-deadline`.
   :parameter timeout: The timeout from which it was made.
   :value remaining: A number of seconds, or :drm:`#f` if there is no deadline. It is 0 if the deadline
     has passed.

.. function:: socket-error

   Signals a :class:`<socket-error>`.

   :signature: socket-error *format-string* #rest *format-arguments* => ()

.. function:: socket-timeout-error

   Signals a :class:`<socket-timeout-error>`.

   :signature: socket-timeout-error *operation* *timeout* => ()
   :parameter operation: A :drm:`<string>`, for the message.
   :parameter timeout: The timeout that expired, for the message.

.. function:: unix-socket-error

   Signals the subclass of :class:`<socket-error>` that is for an ``errno`` value.

   :signature: unix-socket-error *operation* #key *class* *errno* => ()
   :parameter operation: A :drm:`<string>`, for the message.
   :parameter #key class: The class to use. The default depends on *errno*.
   :parameter #key errno: An :drm:`<integer>`. The default is the current value.

.. function:: socket-error-bytes-sent-setter

   Sets the value of :func:`socket-error-bytes-sent`.

   :signature: socket-error-bytes-sent-setter *nbytes* *error* => *nbytes*
   :parameter nbytes: An :drm:`<integer>` or :drm:`#f`.
   :parameter error: An instance of :class:`<socket-error>`.
