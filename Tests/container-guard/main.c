#include "../../LiveContainer/Tweaks/ContainerGuard/CGPaths.c"
#include <assert.h>
#include <dlfcn.h>
#include <pthread.h>
#ifndef __APPLE__
// Linux has no Mach-O import table. Exercise the same wrapper explicitly.
int test_open(const char *p, int flags, ...) { return cg_open(p, flags); }
#endif
#define DENIED(expr) do { errno = 0; assert((expr) && errno == ENOENT); } while (0)
static void *reader(void *unused) {
    for (int i = 0; i < 250; i++) {
        DENIED(cg_access("data/AB/secret", F_OK) < 0);
        assert(cg_access("data/A/tmp", F_OK) == 0);
    }
    return unused;
}
int main(int argc, char **argv) {
    assert(argc == 2);
    // Bound the regression test even if a compiler turns recursion into a loop.
    alarm(20);
    assert(cg_access("data/AB/secret", F_OK) == 0);
    int parent = open("data", O_RDONLY);
    assert(parent >= 0);
    assert(CGStartPaths(getenv("HOST_PATH"), NULL, getenv("GROUP_PATH"), getenv("HOME_PATH"), getenv("BUNDLE_PATH"), NULL, NULL));
    fputs("Guard installed, checking first path before guest load\n", stderr);
    struct stat st;
    assert(cg_stat("data/A/Library/Caches", &st) == 0);
    assert(cg_access("host/Documents/Applications/Mine.app", F_OK) == 0);
    errno = EBADF;
    assert(cg_stat("data/AB", &st) < 0 && errno == ENOENT);
    DENIED(cg_stat("host/Documents/Data/Application/alias", &st) < 0);
    DENIED(cg_realpath("host/Documents/Tweaks/alias", NULL) == NULL);
    DENIED(cg_stat("host/Documents/Tweaks/alias/tmp", &st) < 0);
    DENIED(cg_lstat("data/A/link", &st) < 0);
    DENIED(cg_access("data/A/link/secret", F_OK) < 0);
    DENIED(cg_openat(parent, "A/../AB/secret", O_RDONLY) < 0);
    DENIED(cg_open("data/A/dangling", O_CREAT|O_WRONLY, 0600) < 0);
    DENIED(cg_open("data/AB/new", O_CREAT|O_WRONLY, 0600) < 0);
    DENIED(cg_open("data/A/LCContainerInfo.plist", O_RDONLY) < 0);
    DENIED(cg_fopen("group/LiveContainer/config", "w") == NULL);
    DENIED(cg_opendir("host/Documents/Applications/Other.app") == NULL);
    DENIED(cg_opendir("host/Documents/Tweaks") == NULL);
    DENIED(cg_realpath("data/AB/secret", NULL) == NULL);
    char *path = cg_realpath("data/A/tmp", NULL);
    assert(path); free(path);
    int fd = cg_openat(parent, "A/tmp/fresh", O_WRONLY|O_CREAT, 0600);
    assert(fd >= 0); close(fd); close(parent);
    DIR *d = cg_opendir("data");
    assert(d);
    struct dirent *e = cg_readdir(d);
    assert(e && !strcmp(e->d_name, "A"));
    assert(!cg_readdir(d));
    rewinddir(d);
    struct dirent item;
    assert(!cg_readdir_r(d,&item,&e) && e && !strcmp(e->d_name,"A"));
    assert(!cg_readdir_r(d,&item,&e) && !e);
    closedir(d);
    pthread_t threads[4];
    for (int i=0; i<4; i++) assert(!pthread_create(&threads[i],NULL,reader,NULL));
    for (int i=0; i<4; i++) assert(!pthread_join(threads[i],NULL));
    void *lib = dlopen(argv[1], RTLD_NOW|RTLD_LOCAL);
    if (!lib) fprintf(stderr, "%s\n", dlerror());
    assert(lib);
    int (*entry)(void) = dlsym(lib, "guest_main");
    assert(entry && entry() == 1);
    alarm(0);
    puts("PASS: paths, concurrent readers and late guest constructor + entry");
}
