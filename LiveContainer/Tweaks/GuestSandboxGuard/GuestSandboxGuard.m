#import "GuestSandboxGuard.h"
#import "GSGPolicy.h"
#import "../../../litehook/src/litehook.h"
#import "../../../utils.h"

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <xpc/xpc.h>

extern kern_return_t bootstrap_look_up(mach_port_t bp, const char *name, mach_port_t *sp);

static BOOL installed;
static NSString *hostBundlePath;

static bool systemImage(const char *path) {
    return path && (!strncmp(path, "/System/", 8) || !strncmp(path, "/usr/lib/", 9) ||
                    !strncmp(path, "/Library/Apple/", 15));
}

static bool hostImage(const char *path) {
    if (!path) return false;
    if (systemImage(path)) return true;
    if (strstr(path, "LiveContainerShared.framework")) return true;
    if (strstr(path, "TweakLoader.dylib")) return true;
    if (strstr(path, "SideStoreSupport.framework")) return true;
    if (hostBundlePath.length && !strncmp(path, hostBundlePath.fileSystemRepresentation,
                                          strlen(hostBundlePath.fileSystemRepresentation)))
        return true;
    return false;
}

static bool callerIsGuest(const void *caller) {
    if (!installed) return false;
    Dl_info info = {0};
    if (!caller || !dladdr(caller, &info) || !info.dli_fname) return true;
    return !hostImage(info.dli_fname);
}

BOOL GSGActive(void) { return installed && GSGPolicyActive(); }

BOOL GSGShouldDenyDlopen(const char *path, const void *caller) {
    return GSGActive() && callerIsGuest(caller) && GSGDeniedLibrary(path);
}

BOOL GSGShouldHideSymbol(const char *name, const void *caller) {
    return GSGActive() && callerIsGuest(caller) && GSGDeniedSymbol(name);
}

unsigned GSGScanGuestExecutable(NSString *path) {
    if (!path.length) return 0;
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (!data.length) return 0;
    NSUInteger n = MIN(data.length, (NSUInteger)8 * 1024 * 1024);
    return GSGScanIndicators(data.bytes, n);
}

#pragma mark - Originals

static void *(*orig_dlopen)(const char *, int);
static int (*orig_symlink)(const char *, const char *);
static int (*orig_symlinkat)(const char *, int, const char *);
static int64_t (*orig_sandbox_extension_consume)(const char *);
static xpc_connection_t (*orig_xpc_connection_create_mach_service)(const char *, dispatch_queue_t, uint64_t);
static kern_return_t (*orig_bootstrap_look_up)(mach_port_t, const char *, mach_port_t *);
static ssize_t (*orig_fsgetpath)(char *, size_t, void *, uint64_t);

static void *gsg_dlopen(const char *path, int mode) {
    if (GSGShouldDenyDlopen(path, __builtin_return_address(0))) {
        errno = EPERM;
        return NULL;
    }
    return orig_dlopen(path, mode);
}

static int denySymlink(void) {
    errno = EPERM;
    return -1;
}

static int gsg_symlink(const char *target, const char *linkpath) {
    if (GSGActive() && !GSGSymlinkAllowed(target, linkpath)) return denySymlink();
    return orig_symlink(target, linkpath);
}

static int gsg_symlinkat(const char *target, int fd, const char *linkpath) {
    if (!GSGActive()) return orig_symlinkat(target, fd, linkpath);
    char resolved[PATH_MAX];
    const char *absolute = linkpath;
    if (linkpath && linkpath[0] != '/') {
        if (fd == AT_FDCWD) {
            if (!getcwd(resolved, sizeof resolved)) return denySymlink();
        } else if (fcntl(fd, F_GETPATH, resolved) != 0) {
            return denySymlink();
        }
        size_t n = strlen(resolved);
        if (n + 1 + strlen(linkpath) >= sizeof resolved) return denySymlink();
        resolved[n] = '/';
        strcpy(resolved + n + 1, linkpath);
        absolute = resolved;
    }
    if (!GSGSymlinkAllowed(target, absolute)) return denySymlink();
    return orig_symlinkat(target, fd, linkpath);
}

static int64_t gsg_sandbox_extension_consume(const char *token) {
    if (GSGActive() && callerIsGuest(__builtin_return_address(0))) {
        errno = EPERM;
        return -1;
    }
    return orig_sandbox_extension_consume ? orig_sandbox_extension_consume(token) : -1;
}

static xpc_connection_t gsg_xpc_connection_create_mach_service(const char *name, dispatch_queue_t queue, uint64_t flags) {
    if (GSGActive() && GSGDeniedMachService(name)) return NULL;
    return orig_xpc_connection_create_mach_service(name, queue, flags);
}

static kern_return_t gsg_bootstrap_look_up(mach_port_t bp, const char *name, mach_port_t *sp) {
    if (GSGActive() && GSGDeniedMachService(name)) return KERN_FAILURE;
    return orig_bootstrap_look_up(bp, name, sp);
}

static ssize_t gsg_fsgetpath(char *buf, size_t size, void *fsid, uint64_t objid) {
    if (!orig_fsgetpath) { errno = ENOSYS; return -1; }
    ssize_t n = orig_fsgetpath(buf, size, fsid, objid);
    if (n > 0 && GSGActive() && buf && !GSGSecurityScopedPathAllowed(buf)) {
        errno = ENOENT;
        if (size) buf[0] = 0;
        return -1;
    }
    return n;
}

static void *gsg_container_query_create(void) { errno = EPERM; return NULL; }
static void gsg_container_query_set_class(void *q, uint64_t v) { (void)q; (void)v; }
static void gsg_container_query_set_group_identifiers(void *q, void *v) { (void)q; (void)v; }
static void gsg_container_query_operation_set_part(void *q, uint64_t v) { (void)q; (void)v; }
static void gsg_container_query_operation_set_part_domain(void *q, uint64_t v) { (void)q; (void)v; }
static void gsg_container_query_operation_set_flags(void *q, uint64_t v) { (void)q; (void)v; }
static void *gsg_container_query_get_single_result(void *q) { (void)q; errno = EPERM; return NULL; }
static char *gsg_container_copy_sandbox_token(void *r) { (void)r; return NULL; }
static void gsg_container_query_free(void *q) { (void)q; }

#pragma mark - ObjC hooks

@interface NSFileManager (GSGHooks)
- (BOOL)gsg_createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)dest error:(NSError **)error;
- (BOOL)gsg_createSymbolicLinkAtURL:(NSURL *)url withDestinationURL:(NSURL *)dest error:(NSError **)error;
@end

@implementation NSFileManager (GSGHooks)
- (BOOL)gsg_createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)dest error:(NSError **)error {
    if (GSGActive() && !GSGSymlinkAllowed(dest.fileSystemRepresentation, path.fileSystemRepresentation)) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EPERM userInfo:nil];
        return NO;
    }
    return [self gsg_createSymbolicLinkAtPath:path withDestinationPath:dest error:error];
}
- (BOOL)gsg_createSymbolicLinkAtURL:(NSURL *)url withDestinationURL:(NSURL *)dest error:(NSError **)error {
    if (url.isFileURL && dest.isFileURL && GSGActive() &&
        !GSGSymlinkAllowed(dest.path.fileSystemRepresentation, url.path.fileSystemRepresentation)) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EPERM userInfo:nil];
        return NO;
    }
    return [self gsg_createSymbolicLinkAtURL:url withDestinationURL:dest error:error];
}
@end

@interface NSURL (GSGHooks)
- (BOOL)gsg_startAccessingSecurityScopedResource;
+ (NSURL *)gsg_URLByResolvingBookmarkData:(NSData *)data options:(NSURLBookmarkResolutionOptions)options
                            relativeToURL:(NSURL *)relative bookmarkDataIsStale:(BOOL *)stale error:(NSError **)error;
@end

@implementation NSURL (GSGHooks)
- (BOOL)gsg_startAccessingSecurityScopedResource {
    if (GSGActive() && self.isFileURL && !GSGSecurityScopedPathAllowed(self.path.fileSystemRepresentation))
        return NO;
    return [self gsg_startAccessingSecurityScopedResource];
}
+ (NSURL *)gsg_URLByResolvingBookmarkData:(NSData *)data options:(NSURLBookmarkResolutionOptions)options
                            relativeToURL:(NSURL *)relative bookmarkDataIsStale:(BOOL *)stale error:(NSError **)error {
    if (GSGActive() && data.length && GSGDeniedBookmark(data.bytes, data.length)) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
        return nil;
    }
    NSURL *url = [self gsg_URLByResolvingBookmarkData:data options:options relativeToURL:relative
                                 bookmarkDataIsStale:stale error:error];
    if (GSGActive() && url.isFileURL && !GSGSecurityScopedPathAllowed(url.path.fileSystemRepresentation)) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EPERM userInfo:nil];
        return nil;
    }
    return url;
}
@end

@interface NSXPCConnection (GSGHooks)
- (instancetype)gsg_initWithMachServiceName:(NSString *)name options:(NSXPCConnectionOptions)options;
- (instancetype)gsg_initWithMachServiceName:(NSString *)name;
@end

@implementation NSXPCConnection (GSGHooks)
- (instancetype)gsg_initWithMachServiceName:(NSString *)name options:(NSXPCConnectionOptions)options {
    if (GSGActive() && GSGDeniedMachService(name.UTF8String)) return nil;
    return [self gsg_initWithMachServiceName:name options:options];
}
- (instancetype)gsg_initWithMachServiceName:(NSString *)name {
    if (GSGActive() && GSGDeniedMachService(name.UTF8String)) return nil;
    return [self gsg_initWithMachServiceName:name];
}
@end

static BOOL exchangeInstance(Class cls, SEL original, SEL hook) {
    Method a = class_getInstanceMethod(cls, original);
    Method b = class_getInstanceMethod(cls, hook);
    if (!a || !b) return NO;
    method_exchangeImplementations(a, b);
    return YES;
}

static BOOL exchangeClass(Class cls, SEL original, SEL hook) {
    Method a = class_getClassMethod(cls, original);
    Method b = class_getClassMethod(cls, hook);
    if (!a || !b) return NO;
    method_exchangeImplementations(a, b);
    return YES;
}

static bool guestImageOnly(const mach_header_u *header) {
    Dl_info info = {0};
    if (!header || !dladdr(header, &info) || !info.dli_fname) return false;
    return !hostImage(info.dli_fname);
}

static void rebindGuest(void *replacee, void *replacement) {
    if (replacee && replacement)
        litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, replacee, replacement, guestImageOnly);
}

BOOL GSGInstall(NSString *home, NSString *bundle, NSString *appGroupRoot,
                NSString *parentContainer, NSString *sharedGroupRoot,
                NSString *translator) {
    if (installed) return GSGActive();
    if (!home.length || !bundle.length) return NO;
    hostBundlePath = NSBundle.mainBundle.bundlePath;
    NSString *tmp = getenv("TMPDIR") ? @(getenv("TMPDIR")) : NSTemporaryDirectory();
    NSString *parentGroup = parentContainer.length ? [parentContainer stringByAppendingPathComponent:@"LCAppGroup"] : nil;
    NSString *homeGroup = [home stringByAppendingPathComponent:@"LCAppGroup"];
    if (!GSGStartPolicy(home.fileSystemRepresentation, bundle.fileSystemRepresentation,
                        homeGroup.fileSystemRepresentation, parentGroup.fileSystemRepresentation,
                        sharedGroupRoot.fileSystemRepresentation, tmp.fileSystemRepresentation,
                        translator.fileSystemRepresentation))
        return NO;
    if (appGroupRoot.length) GSGAddAllowedRoot(appGroupRoot.fileSystemRepresentation);
    installed = YES;

    orig_dlopen = dlopen;
    orig_symlink = symlink;
    orig_symlinkat = symlinkat;
    orig_xpc_connection_create_mach_service = xpc_connection_create_mach_service;
    orig_bootstrap_look_up = bootstrap_look_up;
    orig_sandbox_extension_consume = dlsym(RTLD_DEFAULT, "sandbox_extension_consume");
    orig_fsgetpath = dlsym(RTLD_DEFAULT, "fsgetpath");

    // Guest images only: Foundation must keep talking to containermanager.
    rebindGuest(dlopen, gsg_dlopen);
    if (orig_sandbox_extension_consume)
        rebindGuest(orig_sandbox_extension_consume, gsg_sandbox_extension_consume);

    void *mgr = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
    if (mgr) {
        rebindGuest(dlsym(mgr, "container_query_create"), gsg_container_query_create);
        rebindGuest(dlsym(mgr, "container_query_set_class"), gsg_container_query_set_class);
        rebindGuest(dlsym(mgr, "container_query_set_group_identifiers"), gsg_container_query_set_group_identifiers);
        rebindGuest(dlsym(mgr, "container_query_operation_set_part"), gsg_container_query_operation_set_part);
        rebindGuest(dlsym(mgr, "container_query_operation_set_part_domain"), gsg_container_query_operation_set_part_domain);
        rebindGuest(dlsym(mgr, "container_query_operation_set_flags"), gsg_container_query_operation_set_flags);
        rebindGuest(dlsym(mgr, "container_query_get_single_result"), gsg_container_query_get_single_result);
        rebindGuest(dlsym(mgr, "container_copy_sandbox_token"), gsg_container_copy_sandbox_token);
        rebindGuest(dlsym(mgr, "container_query_free"), gsg_container_query_free);
    }

    // Foundation lives in the shared cache and is the usual caller of these.
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, symlink, gsg_symlink, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, symlinkat, gsg_symlinkat, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, xpc_connection_create_mach_service,
                           gsg_xpc_connection_create_mach_service, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, bootstrap_look_up, gsg_bootstrap_look_up, nil);
    if (orig_fsgetpath)
        litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, orig_fsgetpath, gsg_fsgetpath, nil);

    if (!exchangeInstance(NSFileManager.class, @selector(createSymbolicLinkAtPath:withDestinationPath:error:),
                          @selector(gsg_createSymbolicLinkAtPath:withDestinationPath:error:))) return NO;
    exchangeInstance(NSFileManager.class, @selector(createSymbolicLinkAtURL:withDestinationURL:error:),
                     @selector(gsg_createSymbolicLinkAtURL:withDestinationURL:error:));
    if (!exchangeInstance(NSURL.class, @selector(startAccessingSecurityScopedResource),
                          @selector(gsg_startAccessingSecurityScopedResource))) return NO;
    if (!exchangeInstance(NSXPCConnection.class, @selector(initWithMachServiceName:options:),
                          @selector(gsg_initWithMachServiceName:options:))) return NO;
    exchangeInstance(NSXPCConnection.class, @selector(initWithMachServiceName:),
                     @selector(gsg_initWithMachServiceName:));
    if (!exchangeClass(NSURL.class, @selector(URLByResolvingBookmarkData:options:relativeToURL:bookmarkDataIsStale:error:),
                       @selector(gsg_URLByResolvingBookmarkData:options:relativeToURL:bookmarkDataIsStale:error:)))
        return NO;

    return YES;
}
