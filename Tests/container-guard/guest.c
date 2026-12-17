#include <assert.h>
#include <dirent.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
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
#ifdef __APPLE__
    if (getenv("CG_GRANTS")) {
        const char *rom = "data/A/Documents/BloomBox ROMs - GBA/game";
        assert(open(rom,O_RDWR)==-1 && errno==EROFS);
        assert(unlink(rom)==-1 && errno==EROFS);
        assert(rename(rom,"data/A/tmp/move")==-1 && errno==EROFS);
    }
    const char *other = getenv("CG_OTHER");
    struct stat st;
    assert(stat(other, &st) == -1 && errno == ENOENT);
    assert(lstat(other, &st) == -1 && errno == ENOENT);
    assert(access(other, F_OK) == -1 && errno == ENOENT);
    assert(!fopen(other, "r") && errno == ENOENT);
    assert(!realpath(other, NULL) && errno == ENOENT);
    assert(!opendir("data/AB") && errno == ENOENT);
    DIR *d = opendir("data");
    assert(d);
    assert(openat(dirfd(d), "AB/secret", O_RDONLY) == -1 && errno == ENOENT);
    struct dirent *e = readdir(d);
    assert(e && !strcmp(e->d_name, "A") && !readdir(d));
    rewinddir(d);
    struct dirent buf;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    assert(!readdir_r(d, &buf, &e) && e && !strcmp(e->d_name,"A"));
    assert(!readdir_r(d, &buf, &e) && !e);
#pragma clang diagnostic pop
    closedir(d);
#endif
    started = 1;
}
int guest_main(void) { return started; }
