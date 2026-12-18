Module: sockets-impl


define class <socket-error> (<simple-error>) end;

define function socket-error (format-string :: <string>, #rest format-args)
  error(make(<socket-error>,
             format-string: format-string,
             format-arguments: format-args))
end function;

define class <invalid-ip-address> (<socket-error>) end;

define constant <bytes> = type-union(<byte-vector>, <byte-string>);

define constant <port>  = limited(<integer>, min: 0, max: #xffff);
define constant <port?> = false-or(<port>);

// --------------------------------------------------------------------------------
// Debugging

define variable *debug?* = #f;

define function debug (msg, #rest args)
  if (*debug?*)
    if (~ends-with?(msg, "\n"))
      msg := concatenate(msg, "\n");
    end;
    apply(format-out, msg, args);
    force-out();
  end;
end function;

// --------------------------------------------------------------------------------
// Input Buffers

define variable *buffer-default-bytes* :: <uint> = 4096;

// Don't grow the input buffer past this size. I don't expect it ever to get this big
// because receive-line is the only thing that might grow the buffer, and lines don't
// tend to be this long.
define variable *buffer-max-bytes* :: <uint> = 65536;

define primary class <socket-buffer> (<object>)
  sealed slot buffer-data :: <byte-vector>
      = make(<byte-vector>, size: *buffer-default-bytes*, fill: 0),
    init-keyword: data:;
  // To consume data, callers can move buffer-bpos forward (usually to the value of
  // buffer-epos).  New data is read in starting at buffer-epos even if there is room
  // available at bpos == 0.  Only when buffer-epos equals the size of the buffer is the
  // available data moved to bpos == 0 and that space is essentially reclaimed.  The hope
  // is that this avoids unnecessary copying, but ultimately different strategies should
  // be benchmarked.
  sealed slot buffer-bpos :: <uint> = 0; // start of valid (unconsumed) data
  sealed slot buffer-epos :: <uint> = 0; // end of valid (unconsumed) data
end class;

define sealed inline method size
    (buf :: <socket-buffer>) => (size :: <integer>)
  buf.buffer-data.size
end method;

// TODO: Rename; could indicate the number of free bytes or unconsumed bytes.
define inline function available-bytes
    (buf :: <socket-buffer>) => (unconsumed :: <uint>)
  buf.buffer-epos - buf.buffer-bpos
end function;

define inline function buffer-full-at-end?
    (buf :: <socket-buffer>) => (full? :: <boolean>)
  buf.buffer-epos == buf.size
end function;

define constant $cr :: <byte> = as(<byte>, '\r');
define constant $lf :: <byte> = as(<byte>, '\n');

// Ensure that there are at least `count` free bytes (default 1) after `buffer-epos` so
// that new data may be added.  Unconsumed data is slid to the beginning of the buffer if
// that makes enough room, otherwise the buffer is grown.  Signals `<socket-error>` if the
// buffer would have to grow past `*buffer-max-bytes*`.
define method buffer-ensure-space
    (buf :: <socket-buffer>, #key count :: false-or(<uint>)) => ()
  let need :: <uint> = count | 1;
  let data :: <byte-vector> = buf.buffer-data;
  let bpos :: <uint> = buf.buffer-bpos;
  let epos :: <uint> = buf.buffer-epos;
  let nbytes :: <uint> = epos - bpos;
  if (data.size - epos >= need)
    #f                          // Already enough room.
  elseif (data.size - nbytes >= need)
    // Slide buffer data to beginning of buffer to make more room.
    copy-bytes(data, 0, data, bpos, nbytes);
    buf.buffer-bpos := 0;
    buf.buffer-epos := nbytes;
  elseif (nbytes + need > *buffer-max-bytes*)
    socket-error("buffer would exceed the maximum size, %d bytes",
                 *buffer-max-bytes*);
  else
    let new-size = min(max(nbytes + need, floor/(data.size * 3, 2)),
                       *buffer-max-bytes*);
    grow-buffer!(buf, new-size);
  end;
end method;

define method grow-buffer!
    (buf :: <socket-buffer>, new-size :: <uint>) => ()
  let new-data = make(<byte-vector>, size: new-size, fill: 0);
  let bpos = buf.buffer-bpos;
  let nbytes = buf.buffer-epos - bpos;
  copy-bytes(new-data, 0, buf.buffer-data, bpos, nbytes);
  buf.buffer-data := new-data;
  buf.buffer-bpos := 0;
  buf.buffer-epos := nbytes;
end method;

define generic copy-as-string
    (data :: <byte-vector>, bpos :: <uint>, epos :: <uint>) => (string :: <string>);

define method copy-as-string
    (data :: <byte-vector>, bpos :: <uint>, epos :: <uint>) => (string :: <string>)
  let nbytes :: <integer> = epos - bpos;
  let string :: <string> = make(<string>, size: nbytes);
  copy-bytes(string, 0, data, bpos, nbytes);
  string
end method;
