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
