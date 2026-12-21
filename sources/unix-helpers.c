#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>

/* All definitions that are intended to be called by Dylan code should begin with
   "sockets_". */

int sockets_errno (void) {
  return errno;                 /* errno.h */
}

void sockets_clear_errno (void) {
  errno = 0;
}

int sockets_h_errno(void)
{
  return h_errno;               /* netdb.h */
}

void sockets_clear_h_errno(void)
{
  h_errno = 0;                  /* netdb.h */
}

/* fcntl is variadic, and on arm64 macOS variadic arguments are passed differently
   from fixed ones, so it can't safely be called through the C-FFI directly. */

/* Returns 1 if fd is in non-blocking mode, 0 if not, or -1 on error. */
int sockets_get_nonblocking (int fd) {
  int flags = fcntl(fd, F_GETFL);
  if (flags < 0)
    return -1;
  return (flags & O_NONBLOCK) ? 1 : 0;
}

/* Returns 0 on success or -1 on error. */
int sockets_set_nonblocking (int fd, int nonblocking) {
  int flags = fcntl(fd, F_GETFL);
  if (flags < 0)
    return -1;
  flags = nonblocking ? (flags | O_NONBLOCK) : (flags & ~O_NONBLOCK);
  return fcntl(fd, F_SETFL, flags);
}

/* Milliseconds from an arbitrary fixed point, unaffected by changes to the system
   clock. Used to compute timeout deadlines. */
long sockets_monotonic_milliseconds (void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

/* struct timeval's member types differ between platforms, so SO_RCVTIMEO and
   SO_SNDTIMEO are read and written here instead of in Dylan. The value is in
   microseconds; 0 means no timeout. */

int sockets_get_timeval_option (int fd, int level, int name, long *microseconds) {
  struct timeval tv;
  socklen_t len = sizeof(tv);
  int status = getsockopt(fd, level, name, &tv, &len);
  if (status == 0)
    *microseconds = (long)tv.tv_sec * 1000000 + tv.tv_usec;
  return status;
}

int sockets_set_timeval_option (int fd, int level, int name, long microseconds) {
  struct timeval tv;
  tv.tv_sec = microseconds / 1000000;
  tv.tv_usec = microseconds % 1000000;
  return setsockopt(fd, level, name, &tv, sizeof(tv));
}
