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
// Input Buffers

define variable *buffer-default-bytes* :: <uint> = 4096;

// Don't grow the input buffer past this size. I don't expect it ever to get this big
// because receive-line is the only thing that might grow the buffer, and lines don't
// tend to be this long.
define variable *buffer-max-bytes* :: <uint> = 65536;

define abstract primary class <socket-buffer> (<object>)
  // To consume data, callers can move buffer-bpos forward (usually to the value of
  // buffer-epos).  New data is read in starting at buffer-epos even if there is room
  // available at bpos == 0.  Only when buffer-epos equals the size of the buffer is the
  // available data moved to bpos == 0 and that space is essentially reclaimed.  The hope
  // is that this avoids unnecessary copying, but ultimately different strategies should
  // be benchmarked.
  slot buffer-bpos :: <uint> = 0; // start of data
  slot buffer-epos :: <uint> = 0; // end of data
end class;

define generic buffer-data
    (buf :: <socket-buffer>) => (data :: <vector>);

define sealed primary class <byte-buffer> (<socket-buffer>)
  slot buffer-data :: <byte-vector>
      = make(<byte-vector>, size: *buffer-default-bytes*, fill: 0),
    init-keyword: data:;
end class;

define sealed primary class <byte-char-buffer> (<socket-buffer>)
  slot buffer-data :: <byte-string>
      = make(<byte-string>, size: *buffer-default-bytes*, fill: '\0'),
    init-keyword: data:;
end class;

define sealed inline method size
    (buf :: <socket-buffer>) => (size :: <integer>)
  buf.buffer-data.size
end method;

define inline function available-bytes
    (buf :: <socket-buffer>) => ( :: <uint>)
  buf.buffer-epos - buf.buffer-bpos
end function;

define inline function buffer-full-at-end?
    (buf :: <socket-buffer>) => (full? :: <boolean>)
  buffer-epos == buf.size
end function;

define method buffer-offset-address
    (buf :: <socket-buffer>) => (addr :: <machine-word>, count :: <uint>)
  values(byte-storage-offset-address(buf.buffer-data, buf.buffer-epos),
         buf.size - buf.buffer-epos)
end method;

// Ensure that there is space in the buffer so that new data may be added.  If `count` is
// false then any amount of space is ok, otherwise `count` bytes must be available
// (including any data already in the buffer).
define function buffer-ensure-space
    (buf :: <socket-buffer>, #key count :: false-or(<uint>)) => ()
  let data = buf.buffer-data;
  if (count & data.size < count)
    // Shortcut to avoid both sliding data and then copying it.
    grow-buffer!(buf, count);
  elseif (buf.buffer-bpos > 0)
    // Slide buffer data to beginning of buffer to make more room.
    let bpos :: <uint> = buf.buffer-bpos;
    let epos :: <uint> = buf.buffer-epos;
    let nbytes :: <integer> = epos - bpos;
    copy-bytes(data, 0, data, bpos, nbytes);
    buf.buffer-bpos := 0;
    buf.buffer-epos := nbytes;
  elseif (data.size <= *buffer-max-bytes*)
    let new-size = min(floor/(buf.size * 3, 2), *buffer-max-bytes*);
    grow-buffer!(buf, iff(count,
                          max(count, new-size),
                          new-size));
  else
    socket-error("buffer has reached the maximum size, %d bytes",
                 *buffer-max-bytes*);
  end;
end function;

define method grow-buffer!
    (buf :: <byte-buffer>, new-size :: <uint>)
  let new-data = make(<byte-vector>, size: new-size, fill: 0);
  let bpos = buf.buffer-bpos;
  let nbytes = buf.buffer-epos - bpos;
  copy-bytes(new-data, 0, buf.buffer-data, bpos, nbytes);
  buf.buffer-data := new-data;
  buf.buffer-bpos := 0;
  buf.buffer-epos := nbytes;
end method;

define method grow-buffer!
    (buf :: <byte-char-buffer>, new-size :: <uint>)
  let new-data = make(<byte-string>, size: new-size, fill: '\0');
  let bpos = buf.buffer-bpos;
  let nbytes = buf.buffer-epos - bpos;
  copy-bytes(new-data, 0, buf.buffer-data, bpos, nbytes);
  buf.buffer-data := new-data;
  buf.buffer-bpos := 0;
  buf.buffer-epos := nbytes;
end method;
