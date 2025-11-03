#include <errno.h>
#include <netdb.h>

/* All definitions that are intended to be called by Dylan code should begin with
   "sockets_". */

int sockets_errno (void) {
  return errno;                 /* errno.h */
}

int sockets_h_errno(void)
{
  return h_errno;               /* netdb.h */
}
