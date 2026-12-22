Module: sockets-impl

// Linux versions of C structs and functions whose definitions differ from the
// BSD-derived platforms.  On Linux the sockaddr structs have no length field and
// sa_family_t is 16 bits.  See bsd-c-ffi.dylan for Darwin and FreeBSD.

// Note that ai_addr precedes ai_canonname on Linux, the reverse of the BSD order.
define c-struct <addrinfo>
  slot ai-flags     :: <c-int>;
  slot ai-family    :: <c-int>;
  slot ai-socktype  :: <c-int>;
  slot ai-protocol  :: <c-int>;
  constant slot ai-addrlen   :: <socklen-t>;
  constant slot ai-addr      :: <sockaddr*>;
  constant slot ai-canonname :: <c-char*>;
  constant slot ai-next      :: <addrinfo*>;
  pointer-type-name: <addrinfo*>;
end c-struct;

ignore(ai-flags, ai-socktype, ai-protocol, ai-addrlen, ai-canonname);

define c-pointer-type <addrinfo**> => <addrinfo*>;

define c-struct <sockaddr>
  constant slot sa-family :: <c-unsigned-short>;
  array    slot sa-data   :: <c-char>, length: 14;
  pointer-type-name: <sockaddr*>;
end c-struct;

ignore(sa-family, sa-data, sa-data-setter);

define c-struct <sockaddr-un>
        slot sun-family :: <c-unsigned-short>;
  array slot %sun-path  :: <c-char>, length: $sun-path-size;
  pointer-type-name: <sockaddr-un*>;
end c-struct;

ignore(<sockaddr-un>, sun-family, sun-family-setter);

// struct sockaddr_storage { sa_family_t ss_family; char __ss_padding[118];
//                           unsigned long __ss_align; };
// 128 bytes total. The padding/alignment fields are collapsed into one array.
define c-struct <sockaddr-storage>
        slot ss-family :: <c-unsigned-short>; // sa_family_t
  array slot ss-pad    :: <c-char>, length: 126;
  pointer-type-name: <sockaddr-storage*>;
end c-struct;

ignore(ss-family, ss-pad, ss-family-setter, ss-pad-setter);

// The C IPv4 address structure.
define c-struct <sockaddr-in>
        slot sin-family :: <c-unsigned-short>;
        slot sin-port   :: <in-port-t>;
        slot sin-addr   :: <c-unsigned-int>, address-getter: sin-addr*; // 32 bits
  array slot sin-zero   :: <c-char>, length: 8;
  pointer-type-name: <sockaddr-in*>;
end c-struct;

ignore(sin-family, sin-family-setter, sin-addr, sin-zero, sin-addr-setter,
       sin-zero-setter);

// The C IPv6 address structure.
define c-struct <sockaddr-in6>
        slot sin6-family   :: <c-unsigned-short>;
        slot sin6-port     :: <in-port-t>;
        slot sin6-flowinfo :: <c-unsigned-int>; // 32 bits
  array slot sin6-addr     :: <c-char>, length: 16, address-getter: sin6-addr*;
        slot sin6-scope-id :: <c-unsigned-int>;
  pointer-type-name: <sockaddr-in6*>;
end c-struct;

ignore(sin6-family, sin6-port, sin6-flowinfo, sin6-addr, sin6-scope-id,
       sin6-family-setter, sin6-port-setter, sin6-flowinfo-setter,
       sin6-addr-setter, sin6-scope-id-setter);

// Linux sockaddr structs have no length field, so there is nothing to do.
define inline function set-sockaddr-length
    (storage :: <sockaddr-storage*>, length :: <integer>) => ()
  ignore(storage, length);
end function;

// glibc's strerror_r is the GNU variant, which returns a char* and may not use the
// buffer. __xpg_strerror_r is the POSIX (XSI) variant, which returns an int.
define c-function c-strerror-r
  c-name: "__xpg_strerror_r";
  parameter errnum :: <c-int>;
  parameter strerrbuf :: <c-string>;
  parameter buflen :: <c-size-t>;
  result status :: <c-int>;
end c-function;

// The type of poll's nfds argument.
define constant <nfds-t> = <c-unsigned-long>;
