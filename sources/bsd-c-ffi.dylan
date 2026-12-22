Module: sockets-impl

// C structs and functions whose definitions are shared by the BSD-derived platforms
// (Darwin and FreeBSD).  On these platforms each sockaddr struct starts with a one-byte
// length field and sa_family_t is 8 bits.  See linux-c-ffi.dylan for the Linux versions.

define c-struct <addrinfo>
  slot ai-flags     :: <c-int>;
  slot ai-family    :: <c-int>;
  slot ai-socktype  :: <c-int>;
  slot ai-protocol  :: <c-int>;
  constant slot ai-addrlen   :: <socklen-t>;
  constant slot ai-canonname :: <c-char*>;
  constant slot ai-addr      :: <sockaddr*>;
  constant slot ai-next      :: <addrinfo*>;
  pointer-type-name: <addrinfo*>;
end c-struct;

ignore(ai-flags, ai-socktype, ai-protocol, ai-addrlen, ai-canonname);

define c-pointer-type <addrinfo**> => <addrinfo*>;

define c-struct <sockaddr>
  constant slot sa-len    :: <c-unsigned-char>;
  constant slot sa-family :: <c-unsigned-char>;
  array    slot sa-data   :: <c-char>, length: 14;
  pointer-type-name: <sockaddr*>;
end c-struct;

ignore(sa-len, sa-family, sa-data, sa-data-setter);

define c-struct <sockaddr-un>
        slot sun-len    :: <c-unsigned-char>;
        slot sun-family :: <c-unsigned-char>;
  array slot %sun-path  :: <c-char>, length: $sun-path-size;
  pointer-type-name: <sockaddr-un*>;
end c-struct;

ignore(<sockaddr-un>, sun-len, sun-family, sun-family-setter, sun-len-setter);

/*
struct sockaddr_storage {
	__uint8_t       ss_len;         /* address length */
	sa_family_t     ss_family;      /* [XSI] address family */
	char                    __ss_pad1[_SS_PAD1SIZE];
	__int64_t       __ss_align;     /* force structure storage alignment */
	char                    __ss_pad2[_SS_PAD2SIZE];
};
*/
// 128 bytes total. The padding/alignment fields are collapsed into one array.
define c-struct <sockaddr-storage>
        slot ss-len    :: <c-unsigned-char>; // __uint8_t
        slot ss-family :: <c-unsigned-char>; // sa_family_t
  array slot ss-pad    :: <c-char>, length: 126;
  pointer-type-name: <sockaddr-storage*>;
end c-struct;

ignore(ss-len, ss-family, ss-pad, ss-len-setter, ss-family-setter, ss-pad-setter);

// The C IPv4 address structure.
define c-struct <sockaddr-in>
        slot sin-len    :: <c-unsigned-char>;
        slot sin-family :: <c-unsigned-char>;
        slot sin-port   :: <in-port-t>;
        slot sin-addr   :: <c-unsigned-int>, address-getter: sin-addr*; // 32 bits
  array slot sin-zero   :: <c-char>, length: 8;
  pointer-type-name: <sockaddr-in*>;
end c-struct;

ignore(sin-family, sin-family-setter, sin-addr, sin-len, sin-zero, sin-addr-setter,
       sin-len-setter, sin-zero-setter);

// The C IPv6 address structure.
define c-struct <sockaddr-in6>
        slot sin6-len      :: <c-unsigned-char>;
        slot sin6-family   :: <c-unsigned-char>;
        slot sin6-port     :: <in-port-t>;
        slot sin6-flowinfo :: <c-unsigned-int>; // 32 bits
  array slot sin6-addr     :: <c-char>, length: 16, address-getter: sin6-addr*;
        slot sin6-scope-id :: <c-unsigned-int>;
  pointer-type-name: <sockaddr-in6*>;
end c-struct;

ignore(sin6-len, sin6-family, sin6-port, sin6-flowinfo, sin6-addr, sin6-scope-id,
       sin6-len-setter, sin6-family-setter, sin6-port-setter, sin6-flowinfo-setter,
       sin6-addr-setter, sin6-scope-id-setter);

// Store the length of the specific sockaddr struct in the generic storage. BSD systems
// have a length byte in the struct.
define inline function set-sockaddr-length
    (storage :: <sockaddr-storage*>, length :: <integer>) => ()
  storage.ss-len := length;
end function;

// The POSIX (XSI) strerror_r, which returns an int.
define c-function c-strerror-r
  c-name: "strerror_r";
  parameter errnum :: <c-int>;
  parameter strerrbuf :: <c-string>;
  parameter buflen :: <c-size-t>;
  result status :: <c-int>;
end c-function;

// The type of poll's nfds argument.
define constant <nfds-t> = <c-unsigned-int>;
