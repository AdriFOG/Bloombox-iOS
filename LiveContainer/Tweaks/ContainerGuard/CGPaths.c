// In-process hardening only. Direct system calls (including ARM svc) bypass
// these import hooks. This is not a kernel sandbox or a race-free filesystem.
#include "CGPaths.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include "fishhook/fishhook.h"
#endif

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
// Keep the original call indirect even at -Os. An optimized direct call
// would go through the import slot that fishhook replaces in guest images.
// Later images must never populate these pointers from their lazy stubs.
#define ORIGINAL(fn) static __typeof__(&fn) volatile sys_##fn = fn
ORIGINAL(open); ORIGINAL(openat); ORIGINAL(stat); ORIGINAL(lstat);
ORIGINAL(access); ORIGINAL(fopen); ORIGINAL(opendir); ORIGINAL(realpath);
ORIGINAL(unlink); ORIGINAL(unlinkat); ORIGINAL(rename); ORIGINAL(renameat);
ORIGINAL(remove); ORIGINAL(mkdir); ORIGINAL(mkdirat); ORIGINAL(rmdir);
ORIGINAL(truncate); ORIGINAL(link); ORIGINAL(symlink); ORIGINAL(creat);
ORIGINAL(readdir); ORIGINAL(readdir_r); ORIGINAL(symlinkat);

typedef char Path[PATH_MAX];
static struct {
    Path host, process, group, home, bundle, parentGroup, translator;
    Path localData, sharedData, deviceData, metadata;
    bool active;
} roots;
static _Thread_local unsigned resolving;

static bool join(Path out, const char *base, const char *name) {
    int length = snprintf(out, PATH_MAX, "%s%s%s", base, !strcmp(base,"/") ? "" : "/", name);
    if (length >= 0 && length < PATH_MAX) return true;
    errno = ENAMETOOLONG;
    return false;
}
static bool under(const char *path, const char *root) {
    size_t n = strlen(root);
    return n && !strncasecmp(path, root, n) && (!path[n] || path[n] == '/');
}
static struct { Path path; bool writable; } grants[24];
static unsigned grantCount;
bool CGHasFolders(void) { return grantCount != 0; }

static bool protectedPath(const char *input, Path out);
bool CGAddFolder(const char *host, const char *target, bool writable) {
    if (roots.active || grantCount >= 24 || !host || !target) return false;
    Path base, docs, path;
    struct stat st;
    if (!protectedPath(host,base) || !join(docs,base,"Documents") ||
        !sys_realpath(target,path) || !under(path,docs) || !path[strlen(docs)] ||
        sys_stat(path,&st) || !S_ISDIR(st.st_mode)) return false;
    const char *relative = path + strlen(docs) + 1;
    if (!under(relative,"ROMs") && !under(relative,"BIOS") &&
        !under(relative,"Saves") && !under(relative,"BloomBox Files") &&
        !under(relative,"Manzana Files")) return false;
    for (unsigned i=0; i<grantCount; i++)
        if (under(path,grants[i].path) || under(grants[i].path,path)) return false;
    strcpy(grants[grantCount].path,path);
    grants[grantCount++].writable = writable;
    return true;
}
static int grantIndex(const char *path) {
    for (unsigned i=0;i<grantCount;i++)
        if (!strncmp(path,grants[i].path,strlen(grants[i].path)) &&
            under(path,grants[i].path)) return (int)i;
    return -1;
}
static _Thread_local bool checkingWrite;
static bool dataRoot(const char *p) {
    return !strcasecmp(p, roots.localData) ||
           (roots.sharedData[0] && !strcasecmp(p, roots.sharedData)) ||
           (roots.deviceData[0] && !strcasecmp(p, roots.deviceData));
}
static bool allowed(const char *p) {
    int grant = grantIndex(p);
    if (grant >= 0) {
        if (!checkingWrite) return true;
        // Even writable grants never allow deleting or renaming the root.
        if (!grants[grant].writable || !strcasecmp(p,grants[grant].path)) {
            errno = EROFS;
            return false;
        }
        return true;
    }
    if (under(p, roots.metadata)) return false;
    if (under(p, roots.home) || under(p, roots.bundle) ||
        under(p, roots.parentGroup) || under(p, roots.translator)) return true;
    if (dataRoot(p)) return !checkingWrite; // enumeration is filtered separately
    return !under(p, roots.host) && !under(p, roots.process) &&
           !under(p, roots.group) && !under(p, roots.deviceData);
}

// Check the spelling as well as the final destination. For example, a
// symlink inside another profile must not make its name visible just because
// it points back to the active guest. Only the canonical check can grant access.
static bool permittedSpelling(const char *absolute) {
    Path normal;
    size_t n = 0;
#ifdef __APPLE__
    if (!strncmp(absolute, "/var/", 5)) {
        memcpy(normal, "/private", 8);
        n = 8;
    }
#endif
    while (*absolute) {
        if (*absolute == '/') { absolute++; continue; }
        size_t len = strcspn(absolute, "/");
        if (len == 2 && !memcmp(absolute, "..", 2)) {
            while (n && normal[--n] != '/') {}
        } else if (len != 1 || absolute[0] != '.') {
            if (n + len + 2 > sizeof normal) return false;
            normal[n++] = '/';
            memcpy(normal+n, absolute, len);
            n += len;
        }
        absolute += len;
    }
    normal[n] = 0;
    return allowed(normal);
}

static bool directoryPath(int fd, Path out) {
    if (fd == AT_FDCWD) return getcwd(out, PATH_MAX) != NULL;
#ifdef __APPLE__
    return fcntl(fd, F_GETPATH, out) == 0;
#else
    char link[64];
    snprintf(link, sizeof link, "/proc/self/fd/%d", fd);
    ssize_t n = readlink(link, out, PATH_MAX - 1);
    if (n < 0 || n == PATH_MAX - 1) return false;
    out[n] = 0;
    return true;
#endif
}

// realpath needs an existing target. For creation, walk back to the nearest
// existing parent. Never follow a dangling symlink through O_CREAT, and never
// normalize ".." across an unexamined component.
static bool resolveAllowed(char *absolute) {
    Path canonical;
    if (sys_realpath(absolute, canonical)) return allowed(canonical);
    if (errno != ENOENT && errno != ENOTDIR) return false;
    size_t n = strlen(absolute);
    while (n > 1 && absolute[n-1] == '/') absolute[--n] = 0;
    for (;;) {
        struct stat st;
        if (sys_lstat(absolute, &st) == 0 || (errno != ENOENT && errno != ENOTDIR)) return false;
        char *last = strrchr(absolute, '/');
        if (!last || !strcmp(last+1, "..") || !strcmp(last+1, ".")) return false;
        char component[NAME_MAX + 1];
        if (strlen(last+1) > NAME_MAX) return false;
        strcpy(component, last+1);
        if (last == absolute) absolute[1] = 0;
        else *last = 0;
        if (sys_realpath(absolute, canonical)) {
            Path candidate;
            return join(candidate, canonical, component) && allowed(candidate) && !dataRoot(candidate);
        }
        if (last == absolute || (errno != ENOENT && errno != ENOTDIR)) return false;
    }
}
static bool visibleAt(int fd, const char *path) {
    if (!roots.active || resolving || !path || !*path) return true;
    int saved = errno;
    resolving++;
    errno = 0;
    Path absolute, base;
    bool ok;
    if (*path == '/') {
        ok = strnlen(path, PATH_MAX) < PATH_MAX;
        if (ok) strcpy(absolute, path);
        else errno = ENAMETOOLONG;
    } else {
        ok = directoryPath(fd, base) && join(absolute, base, path);
    }
    if (ok) ok = permittedSpelling(absolute) && resolveAllowed(absolute);
    int failure = errno;
    resolving--;
    errno = ok ? saved : (failure == EBADF || failure == ENAMETOOLONG || failure == EROFS ? failure : ENOENT);
    return ok;
}
bool CGVisible(const char *path) { return visibleAt(AT_FDCWD, path); }

static bool writableAt(int fd, const char *path) {
    if (!grantCount) return visibleAt(fd,path);
    bool saved = checkingWrite;
    checkingWrite = true;
    bool ok = visibleAt(fd,path);
    checkingWrite = saved;
    return ok;
}
bool CGMayWrite(const char *path) { return writableAt(AT_FDCWD,path); }
static bool mayOpen(int fd, const char *path, int flags) {
    if ((flags & O_ACCMODE) != O_RDONLY || (flags & (O_CREAT|O_TRUNC|O_APPEND)))
        return writableAt(fd,path);
    return visibleAt(fd,path);
}
static int cg_open(const char *p, int flags, ...) {
    if (!mayOpen(AT_FDCWD,p,flags)) return -1;
    if (!(flags & O_CREAT)) return sys_open(p, flags);
    va_list args; va_start(args, flags);
    int mode = va_arg(args, int); va_end(args);
    return sys_open(p, flags, mode);
}
static int cg_openat(int fd, const char *p, int flags, ...) {
    if (!mayOpen(fd,p,flags)) return -1;
    if (!(flags & O_CREAT)) return sys_openat(fd, p, flags);
    va_list args; va_start(args, flags);
    int mode = va_arg(args, int); va_end(args);
    return sys_openat(fd, p, flags, mode);
}
static int cg_stat(const char *p, struct stat *s) { return CGVisible(p) ? sys_stat(p,s) : -1; }
static int cg_lstat(const char *p, struct stat *s) { return CGVisible(p) ? sys_lstat(p,s) : -1; }
static int cg_access(const char *p, int mode) { return ((mode & W_OK) ? CGMayWrite(p) : CGVisible(p)) ? sys_access(p,mode) : -1; }
static FILE *cg_fopen(const char *p, const char *mode) { return ((mode && strpbrk(mode,"wa+x")) ? CGMayWrite(p) : CGVisible(p)) ? sys_fopen(p,mode) : NULL; }
static int cg_unlink(const char *p) { return CGMayWrite(p) ? sys_unlink(p) : -1; }
static int cg_unlinkat(int fd,const char *p,int flags) { return writableAt(fd,p) ? sys_unlinkat(fd,p,flags) : -1; }
static int cg_rename(const char *a,const char *b) { return CGMayWrite(a) && CGMayWrite(b) ? sys_rename(a,b) : -1; }
static int cg_renameat(int f,const char *a,int g,const char *b) {
    return writableAt(f,a) && writableAt(g,b) ? sys_renameat(f,a,g,b) : -1;
}
static int cg_remove(const char *p) { return CGMayWrite(p) ? sys_remove(p) : -1; }
static int cg_mkdir(const char *p,mode_t mode) { return CGMayWrite(p) ? sys_mkdir(p,mode) : -1; }
static int cg_mkdirat(int fd,const char *p,mode_t mode) { return writableAt(fd,p) ? sys_mkdirat(fd,p,mode) : -1; }
static int cg_rmdir(const char *p) { return CGMayWrite(p) ? sys_rmdir(p) : -1; }
static int cg_truncate(const char *p,off_t length) { return CGMayWrite(p) ? sys_truncate(p,length) : -1; }
static int cg_creat(const char *p,mode_t mode) { return CGMayWrite(p) ? sys_creat(p,mode) : -1; }
static int cg_link(const char *a,const char *b) { return CGMayWrite(a) && CGMayWrite(b) ? sys_link(a,b) : -1; }
static bool symlinkTargetAllowed(const char *target, const char *linkpath) {
    if (!target || !linkpath) return false;
    if (target[0] == '/') return CGVisible(target);
    Path parent, resolved;
    if (!directoryPath(AT_FDCWD, parent)) return false;
    if (linkpath[0] == '/') {
        strcpy(parent, linkpath);
    } else if (!join(parent, parent, linkpath)) {
        return false;
    }
    char *slash = strrchr(parent, '/');
    if (!slash) return CGVisible(target);
    if (slash == parent) parent[1] = 0; else *slash = 0;
    return join(resolved, parent, target) && CGVisible(resolved);
}
static int cg_symlink(const char *a,const char *b) {
    return CGMayWrite(b) && symlinkTargetAllowed(a,b) ? sys_symlink(a,b) : -1;
}
static int cg_symlinkat(const char *a,int fd,const char *b) {
    Path absolute;
    if (!b) return -1;
    if (b[0] == '/') strcpy(absolute, b);
    else if (!directoryPath(fd, absolute) || !join(absolute, absolute, b)) return -1;
    return CGMayWrite(absolute) && symlinkTargetAllowed(a, absolute) ? sys_symlinkat(a, fd, b) : -1;
}
static DIR *cg_opendir(const char *p) { return CGVisible(p) ? sys_opendir(p) : NULL; }
static char *cg_realpath(const char *p, char *buffer) {
    if (!roots.active || resolving || !p || !*p) return sys_realpath(p,buffer);
    Path resolved;
    resolving++;
    char *result = sys_realpath(p,resolved);
    resolving--;
    if (!result) {
        int e = errno;
        if (CGVisible(p)) errno = e;
        return NULL;
    }
    if (!allowed(result) || !CGVisible(p)) { errno = ENOENT; return NULL; }
    return buffer ? strcpy(buffer,result) : strdup(result);
}

static bool visibleEntry(DIR *dir, const struct dirent *entry) {
    if (!roots.active || resolving) return true;
    int saved = errno;
    const char *name = entry->d_name;
    Path base;
    bool ok = directoryPath(dirfd(dir), base);
    if (ok && dataRoot(base)) {
        // Check the actual entry name too. An alias must not disclose another UUID.
        Path child;
        ok = join(child, base, name) && !strcmp(child, roots.home);
    } else if (ok && (!strcmp(name, ".") || !strcmp(name, ".."))) {
        ok = allowed(base);
    }
    if (ok && strcmp(name, ".") && strcmp(name, "..")) ok = visibleAt(dirfd(dir), name);
    errno = saved;
    return ok;
}
static struct dirent *cg_readdir(DIR *dir) {
    struct dirent *entry;
    do { entry = sys_readdir(dir); } while (entry && !visibleEntry(dir,entry));
    return entry;
}
static int cg_readdir_r(DIR *dir, struct dirent *buf, struct dirent **result) {
    int status;
    do { status = sys_readdir_r(dir,buf,result); }
    while (!status && *result && !visibleEntry(dir,*result));
    return status;
}

// A LiveProcess bookmark can grant a child directory without access to
// the host root. Use the absolute host path as a deny rule only. Paths in
// the allow list always require a successful realpath.
static bool protectedPath(const char *input, Path out) {
    if (!input || input[0] != '/' || !strcmp(input, "/")) return false;
    if (sys_realpath(input, out)) return strcmp(out, "/") != 0;
    if (errno != EACCES && errno != EPERM) return false;
    if (strstr(input, "/../") || strstr(input, "/./") || strstr(input, "//")) return false;
    const char *prefix = !strncmp(input, "/var/", 5) ? "/private" : "";
    int count = snprintf(out, PATH_MAX, "%s%s", prefix, input);
    return count > 1 && count < PATH_MAX;
}

static bool rootPath(const char *input, Path out) {
    return input && input[0] == '/' && sys_realpath(input, out) && strcmp(out, "/");
}
bool CGStartPaths(const char *host, const char *process, const char *group,
                  const char *home, const char *bundle, const char *parentGroup,
                  const char *translator) {
    if (roots.active || !protectedPath(host, roots.host) || !rootPath(home, roots.home) ||
        !rootPath(bundle, roots.bundle) || (process && !rootPath(process, roots.process)) ||
        (group && !protectedPath(group, roots.group)) ||
        (parentGroup && !rootPath(parentGroup, roots.parentGroup)) ||
        (translator && !rootPath(translator, roots.translator))) return false;
    if (!join(roots.localData, roots.host, "Documents/Data/Application") ||
        (group && !join(roots.sharedData, roots.group, "LiveContainer/Data/Application")) ||
        !join(roots.metadata, roots.home, "LCContainerInfo.plist")) return false;
    // The iOS data root is one level above the host UUID. Never whitelist
    // that UUID wholesale, since it contains all the local guests.
    strcpy(roots.deviceData, roots.host);
    char *slash = strrchr(roots.deviceData, '/');
    *slash = 0;
    size_t length = strlen(roots.deviceData);
    const char *suffix = "/Data/Application";
    if (length < strlen(suffix) || strcmp(roots.deviceData+length-strlen(suffix), suffix))
        roots.deviceData[0] = 0;
    if (under(roots.localData, roots.home) || under(roots.localData, roots.bundle) ||
        (group && (under(roots.sharedData, roots.home) || under(roots.sharedData, roots.bundle))) ||
        under(roots.host, roots.home) || under(roots.host, roots.bundle) ||
        (group && (under(roots.group,roots.home) || under(roots.group,roots.bundle))) ||
        dataRoot(roots.home) || dataRoot(roots.bundle)) return false;
    roots.active = true;
#ifdef __APPLE__
#define BIND(fn) { #fn, (void *)cg_##fn, NULL }
    struct rebinding hooks[] = {
        BIND(open), BIND(openat), BIND(stat), BIND(lstat), BIND(access),
        BIND(fopen), BIND(opendir), BIND(realpath), BIND(readdir), BIND(readdir_r),
        {"realpath$DARWIN_EXTSN", (void *)cg_realpath, NULL},
        {"stat$INODE64", (void *)cg_stat, NULL}, {"lstat$INODE64", (void *)cg_lstat, NULL},
        {"readdir$INODE64", (void *)cg_readdir, NULL},
        {"readdir_r$INODE64", (void *)cg_readdir_r, NULL},
        {"opendir$INODE64", (void *)cg_opendir, NULL},
        BIND(unlink), BIND(unlinkat), BIND(rename), BIND(renameat),
        BIND(remove), BIND(mkdir), BIND(mkdirat), BIND(rmdir),
        BIND(truncate), BIND(creat), BIND(link), BIND(symlink), BIND(symlinkat)
    };
    size_t count = sizeof hooks / sizeof hooks[0];
    if (!grantCount) {
        while (count && strcmp(hooks[count-1].name,"opendir$INODE64")) count--;
    }
    if (rebind_symbols(hooks, count) != 0) return false;
#endif
    return true;
}
#pragma clang diagnostic pop
