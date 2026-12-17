#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>
#ifndef __APPLE__
extern int test_open(const char *, int, ...);
#define open test_open
#endif

static int started;
__attribute__((constructor)) static void guest_init(void) {
    errno = 0;
    assert(open(getenv("CG_OTHER"), O_RDONLY) == -1 && errno == ENOENT);
    int fd = open(getenv("CG_OWN"), O_RDONLY);
    assert(fd >= 0);
    close(fd);
    started = 1;
}
int guest_main(void) { return started; }
