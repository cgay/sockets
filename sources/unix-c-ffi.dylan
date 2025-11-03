Module: sockets-impl

// TODO: non-Darwin platform differences

// Note: as I (cgay) understand it, all of these C data structures operate on network
// addresses in network byte order. Meaning, for example, that if an IPv4 address is
// encoded into a uint32_t then 0.0.0.1 will be encoded as 0x01000000 (big endian).  In
// general we avoid needing to manage that by using inet_ntop and similar functions.

define constant <bytes> = type-union(<byte-vector>, <byte-string>);

// A <c-bytes> turns a <bytes> into the <machine-word> address of the start of its
// storage and may be used for C parameters that are char* or void* byte arrays.
define simple-C-mapped-subtype <c-bytes> (<C-void*>)
  export-map <bytes>,
    export-function: byte-storage-address;
  // I now realize why Bruce used the following definition instead. It doesn't assume
  // the data starts at index 0 in buffer. The caller instead can pass
  // byte-storage-offset-address(buffer, i).  Use both?  Anyway, deal with it later.
  // export-map <machine-word>, export-function: identity;
end;

define constant $somaxconn = 128;

define enum address-family ()
  $af-inet  =  2 "AF_INET";
  $af-inet6 = 30 "AF_INET6";  // TODO: 10 on Linux

  // TODO: AF_UNIX. Others too?  As yet unsure how many of the more esoteric networking
  //       protocols we should support.
end enum;

define enum socket-type ()
  $sock-stream    = 1 "SOCK_STREAM";
  $sock-dgram     = 2 "SOCK_DGRAM";
  $sock-raw       = 3 "SOCK_RAW";
  // $sock-rdm       = 4 "SOCK_RDM";       // Reliably Delivered Message (not POSIX)
  $sock-seqpacket = 5 "SOCK_SEQPACKET"; // Sequenced package stream
end enum;

define enum socket-protocols ()
  $protocol-unspecified = 0;
end enum;

define constant <socklen-t>  = <c-unsigned-int>; // 32 bits
define constant <socklen-t*> = <c-unsigned-int*>;

/*
struct addrinfo {
	int	ai_flags;	/* AI_PASSIVE, AI_CANONNAME, AI_NUMERICHOST */
	int	ai_family;	/* PF_xxx */
	int	ai_socktype;	/* SOCK_xxx */
	int	ai_protocol;	/* 0 or IPPROTO_xxx for IPv4 and IPv6 */
	socklen_t ai_addrlen;	/* length of ai_addr */
	char	*ai_canonname;	/* canonical name for hostname */
	struct	sockaddr *ai_addr;	/* binary address */
	struct	addrinfo *ai_next;	/* next structure in linked list */
};
*/
define c-struct <addrinfo>
  slot ai-flags :: <c-int>;
  slot ai-family :: <c-int>;
  slot ai-socktype :: <c-int>;
  slot ai-protocol :: <c-int>;
  slot ai-addrlen :: <socklen-t>;
  slot ai-canonname :: <c-char*>;
  slot ai-addr :: <sockaddr*>;
  slot ai-next :: <addrinfo*>;
  pointer-type-name: <addrinfo*>;
end c-struct;

// TODO: remove this
ignorable(ai-flags, ai-family, ai-socktype, ai-protocol, ai-addrlen, ai-canonname, ai-addr, ai-next,
          ai-flags-setter, ai-family-setter, ai-socktype-setter, ai-protocol-setter, ai-addrlen-setter,
          ai-canonname-setter, ai-addr-setter, ai-next-setter);

define c-pointer-type <addrinfo**> => <addrinfo*>;

define c-function c-getaddrinfo
  c-name: "getaddrinfo";
  parameter nodename :: <c-char*>;
  parameter servname :: <c-char*>;
  parameter hints    :: <addrinfo*>;
  parameter res      :: <addrinfo**>;
  result status :: <c-int>;     // 0 = success
end c-function;

// Frees the entire linked list of addrinfos returned from c-getaddrinfo.
define c-function c-freeaddrinfo
  c-name: "freeaddrinfo";
  parameter ai :: <addrinfo*>;
end c-function;

// https://pubs.opengroup.org/onlinepubs/9799919799/functions/socket.html
define c-function c-socket
  c-name: "socket";
  parameter address-family :: <c-int>;
  parameter socket-type    :: <c-int>;
  parameter protocol       :: <c-int>;
  result file-descriptor   :: <c-int>; // -1 = error
end c-function;

define c-function c-listen
  c-name: "listen";
  parameter socket  :: <c-int>;
  parameter backlog :: <c-int>;
  result status :: <c-int>;     // 0 = success
end c-function;

// If macOS and FreeBSD ever start supporting posix_close we should use that instead
// because it seems to guarantee an uninterruptable close.
// https://pubs.opengroup.org/onlinepubs/9799919799/functions/close.html
define c-function c-close
  c-name: "close";
  parameter fd :: <c-int>;
  result status :: <c-int>;     // 0 = success
end c-function;

/*
struct __sockaddr_header {
	__uint8_t           sa_len;
	sa_family_t         sa_family;
};
*/
// Shared socket address fields.
// define c-struct <sockaddr-header>
//   slot sa-len :: <c-unsigned-char>;
//   slot sa-family :: <c-unsigned-char>;
// end c-struct;

/*
struct sockaddr {
	__uint8_t       sa_len;         /* total length */
	sa_family_t     sa_family;      /* [XSI] address family */
	char            sa_data[14];    /* [XSI] addr value */
};
*/
define c-struct <sockaddr>
        slot sa-len    :: <c-unsigned-char>;
        slot sa-family :: <c-unsigned-char>;
  array slot sa-data   :: <c-char>, length: 14;
  pointer-type-name: <sockaddr*>;
end c-struct;

// TODO: remove this
ignorable(sa-len, sa-family, sa-data, sa-len-setter, sa-family-setter, sa-data-setter);

/* Darwin:
struct sockaddr_storage {
	__uint8_t       ss_len;         /* address length = 1 */
	sa_family_t     ss_family;      /* [XSI] address family = 1 */
	char                    __ss_pad1[_SS_PAD1SIZE]; // = 6
	__int64_t       __ss_align;     /* force structure storage alignment */ = 8
	char                    __ss_pad2[_SS_PAD2SIZE]; 128 - 1 - 1 - 6 - 8
};
*/
define c-struct <sockaddr-storage>
        slot ss-len    :: <c-unsigned-char>; // __uint8_t
        slot ss-family :: <c-unsigned-char>; // sa_family_t
  array slot ss-pad1   :: <c-char>, length: 112;
  pointer-type-name: <sockaddr-storage*>;
end c-struct;


define constant <in-port-t> = <c-unsigned-short>;

/*
struct sockaddr_in {
	__uint8_t       sin_len;
	sa_family_t     sin_family;
	in_port_t       sin_port;
	struct  in_addr sin_addr; // uint32 in network byte order
	char            sin_zero[8];
};
*/
// The C IPv4 address structure.
define c-struct <sockaddr-in>
        slot sin-len    :: <c-unsigned-char>;
        slot sin-family :: <c-unsigned-char>;
        slot sin-port   :: <in-port-t>;
        slot sin-addr   :: <c-unsigned-int>, address-getter: sin-addr*; // 32 bits
  array slot sin-zero   :: <c-char>, length: 8;
  pointer-type-name: <sockaddr-in*>;
end c-struct;

// TODO: remove this
ignorable(sin-len, sin-family, sin-port, sin-addr, sin-zero,
          sin-len-setter, sin-family-setter, sin-port-setter, sin-addr-setter, sin-zero-setter);

/*
typedef struct in6_addr {
	union {
		__uint8_t   __u6_addr8[16];
		__uint16_t  __u6_addr16[8];
		__uint32_t  __u6_addr32[4];
	} __u6_addr;                    /* 128-bit IP6 address */
} in6_addr_t;

struct sockaddr_in6 {
	__uint8_t       sin6_len;       /* length of this struct(sa_family_t) */
	sa_family_t     sin6_family;    /* AF_INET6 (sa_family_t) */
	in_port_t       sin6_port;      /* Transport layer port # (in_port_t) */
	__uint32_t      sin6_flowinfo;  /* IP6 flow information */
	struct in6_addr sin6_addr;      /* IP6 address */
	__uint32_t      sin6_scope_id;  /* scope zone index */
};
*/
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

ignorable(sin6-len, sin6-family, sin6-port, sin6-flowinfo, sin6-addr, sin6-scope-id,
          sin6-len-setter, sin6-family-setter, sin6-port-setter, sin6-flowinfo-setter, sin6-addr-setter, sin6-scope-id-setter);

define c-function c-inet-ntop
  c-name: "inet_ntop";
  parameter af  :: <c-int>;
  parameter src :: <c-void*>;
  parameter dst :: <c-char*>;
  parameter len :: <socklen-t>;
  result buffer :: <c-char*>;   // NULL = error
end c-function;

define c-function c-inet-pton
  c-name: "inet_pton";
  parameter af  :: <c-int>;
  parameter src :: <c-char*>;
  parameter dst :: <c-char*>;
  result status :: <c-int>;     // 1 = success, 0 = src invalid, -1 = af unknown
end c-function;

// https://pubs.opengroup.org/onlinepubs/9799919799/functions/htonl.html

define c-function c-htons       // host to network short
  c-name: "htons";
  parameter hostshort :: <c-unsigned-short>;
  result netshort :: <c-unsigned-short>;
end c-function;

define c-function c-ntohs       // network to host short
  c-name: "ntohs";
  parameter hostshort :: <c-unsigned-short>;
  result netshort :: <c-unsigned-short>;
end c-function;

define c-function c-htonl       // host to network long
  c-name: "htonl";
  parameter hostshort :: <c-unsigned-long>; // uint32_t, we hope
  result netshort :: <c-unsigned-short>;    // uint32_t
end c-function;

define c-function c-ntohl       // network to host long
  c-name: "ntohl";
  parameter hostshort :: <c-unsigned-long>; // uint32_t, we hope
  result netshort :: <c-unsigned-short>;    // uint32_t
end c-function;

// int bind(int socket, const struct sockaddr *address, socklen_t address_len);
define c-function c-bind
  c-name: "bind";
  parameter sock-fd     :: <c-int>;
  parameter address     :: <sockaddr*>;
  parameter address_len :: <socklen-t>;
  result status :: <c-int>;     // 0 = success, -1 = error
end c-function;

define c-function c-accept
  c-name: "accept";
  parameter sock-fd     :: <c-int>;
  parameter address     :: <sockaddr*>;
  parameter address_len :: <socklen-t*>;
  result peer-fd :: <c-int>;    // -1 = error
end c-function;

// ssize_t recv(int socket, void *buffer, size_t length, int flags);
define c-function c-recv
  c-name: "recv";
  parameter sock-fd :: <c-int>;
  parameter buffer  :: <c-bytes>;
  parameter length  :: <c-size-t>;
  parameter flags   :: <c-int>;
  result nbytes :: <c-ssize-t>;
end c-function;

// ssize_t send(int socket, const void *buffer, size_t length, int flags);
define c-function c-send
  c-name: "send";
  parameter sock-fd :: <c-int>;
  parameter buffer  :: <c-bytes>;
  parameter length  :: <c-size-t>;
  parameter flags   :: <c-int>;
  result nbytes :: <c-ssize-t>; // -1 = error
end c-function;

define c-function c-connect
  c-name: "connect";
  parameter sock-fd :: <c-int>;
  parameter sockaddr :: <sockaddr*>;
  parameter address_len :: <socklen-t>;
  result status :: <c-int>;
end c-function;
