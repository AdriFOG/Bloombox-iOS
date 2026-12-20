//
//  main.m
//  LiveProcess
//
//  Created by Duy Tran on 3/5/25.
//

#import <dlfcn.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <Security/Security.h>
#import "../LiveContainer/LCSharedUtils.h"
#import "../LiveContainer/FoundationPrivate.h"
#import <UIKit/UIKit.h>
#import <mach-o/dyld.h>
#import "../LiveContainer/utils.h"
#import "../LiveContainer/Tweaks/Tweaks.h"
#import "../SideStoreSupport/XPCServer.h"
#import "../LiveContainer/LivePlugInSupport/PrivateXPC.h"
#import "../LiveContainer/LivePlugInSupport/LivePlugInServer.h"

@interface LiveProcessHandler : NSObject<NSExtensionRequestHandling>
@end
@implementation LiveProcessHandler
static NSExtensionContext *extensionContext;
static NSDictionary *retrievedAppInfo;
+ (NSExtensionContext *)extensionContext {
    return extensionContext;
}

+ (NSDictionary *)retrievedAppInfo {
    return retrievedAppInfo;
}

- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {
    extensionContext = context;
    retrievedAppInfo = [context.inputItems.firstObject userInfo];
    // Return control to LiveContainerMain
    CFRunLoopStop(CFRunLoopGetMain());
}
@end

// Read the actual extension signature before guest hooks can replace bundle identity.
static void BloomBoxReportJITPermissions(void) {
    void *task = SecTaskCreateFromSelf(NULL);
    if (!task) return;
    NSMutableDictionary *report = [@{@"pid": @(getpid()),
        @"timestamp": @([NSDate date].timeIntervalSince1970)} mutableCopy];
    NSDictionary *keys = @{@"debug": @"get-task-allow",
        @"ram": @"com.apple.developer.kernel.increased-memory-limit"};
    for (NSString *name in keys) {
        CFErrorRef error = NULL;
        CFTypeRef value = SecTaskCopyValueForEntitlement(task, (__bridge CFStringRef)keys[name], &error);
        if (!error) report[name] = @(value && CFGetTypeID(value) == CFBooleanGetTypeID() && CFEqual(value, kCFBooleanTrue));
        if (value) CFRelease(value);
        if (error) CFRelease(error);
    }
    CFRelease(task);
    NSURL *root = [LCSharedUtils appGroupPath];
    if (!root) return;
    NSURL *directory = [root URLByAppendingPathComponent:@"Library/BloomBoxJIT/Targets" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *file = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@"%d.json", getpid()]];
    NSData *data = [NSJSONSerialization dataWithJSONObject:report options:0 error:nil];
    [data writeToURL:file options:NSDataWritingAtomic error:nil];
}

// Cross-process breadcrumbs written in the shared container. This is not a
// signal handler: it records safe lifecycle milestones *before* a possible
// exception, without attempting unsafe crash-time Objective-C work.
static void BloomBoxRecordLiveProcessPhase(NSString *phase) {
    NSURL *root = [LCSharedUtils appGroupPath];
    if (!root || !phase) return;
    NSURL *folder = [root URLByAppendingPathComponent:@"Library/BloomBoxDiagnostics" isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:folder
                                withIntermediateDirectories:YES attributes:nil error:nil]) return;
    NSURL *file = [folder URLByAppendingPathComponent:@"liveprocess.log"];
    int fd = open(file.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0600);
    if (fd < 0) return;
    // Bound growth even after repeated child-process crashes. Truncation is
    // best-effort; every future line remains independently parseable.
    struct stat stats;
    if (fstat(fd, &stats) == 0 && stats.st_size > 512 * 1024) {
        (void)ftruncate(fd, 0);
    }
    // Never include bundle identifiers, guest paths, bookmarks or custom payloads.
    NSString *line = [NSString stringWithFormat:@"%.3f pid=%d %@\n",
                      [NSDate date].timeIntervalSince1970, getpid(), phase];
    NSData *bytes = [line dataUsingEncoding:NSUTF8StringEncoding];
    if (bytes.length) (void)write(fd, bytes.bytes, bytes.length);
    close(fd);
}

/// Fail gracefully when a supplied extension payload cannot be opened.
/// Never jump into a NULL function pointer or expose a private payload path.
static int BloomBoxFailRequest(NSString *phase, NSString *detail) {
    BloomBoxRecordLiveProcessPhase(phase);
    NSError *error = [NSError errorWithDomain:@"BloomBox.LiveProcess"
                                        code:106
                                    userInfo:@{NSLocalizedDescriptionKey:
                                                   detail ?: @"No se pudo iniciar la aplicación."}];
    NSExtensionContext *context = [LiveProcessHandler extensionContext];
    if (context) [context cancelRequestWithError:error];
    return 1;
}

extern int LiveContainerMain(int argc, char *argv[]);
extern void BloomBoxNikaidoGuestStart(NSDictionary *profile);
static char **_envp, **_apple = NULL;
int LiveProcessMain(int argc, char *argv[]) {
    BloomBoxRecordLiveProcessPhase(@"liveprocess.started");
    // Let NSExtensionContext initialize, once it's done it will call CFRunLoopStop
    CFRunLoopRun();
    // Ensure app info is delivered
    NSDictionary *appInfo = LiveProcessHandler.retrievedAppInfo;
    if (![appInfo isKindOfClass:[NSDictionary class]]) {
        return BloomBoxFailRequest(@"liveprocess.request.invalid",
                                   @"LiveProcess no recibió los datos de la aplicación.");
    }
    BloomBoxRecordLiveProcessPhase(@"liveprocess.request.received");
    BloomBoxReportJITPermissions();
    
    // Check if we received a request to execute a custom payload
    NSString *customPayloadDylib = appInfo[@"customPayloadDylib"];
    if(customPayloadDylib) {
        BloomBoxRecordLiveProcessPhase(@"liveprocess.custom_payload.requested");
        if (![customPayloadDylib isKindOfClass:[NSString class]] ||
            customPayloadDylib.length == 0) {
            return BloomBoxFailRequest(@"liveprocess.custom_payload.invalid",
                                       @"La ruta del módulo no es válida.");
        }
        void *handle = dlopen(customPayloadDylib.fileSystemRepresentation, RTLD_LAZY);
        if (!handle) {
            return BloomBoxFailRequest(@"liveprocess.custom_payload.dlopen_failed",
                                       @"No se pudo abrir el módulo solicitado.");
        }

        NSString *customPayloadEntry = appInfo[@"customPayloadEntry"];
        if (![customPayloadEntry isKindOfClass:[NSString class]] ||
            customPayloadEntry.length == 0) {
            dlclose(handle);
            return BloomBoxFailRequest(@"liveprocess.custom_payload.entry_missing",
                                       @"El módulo no indicó una función de inicio.");
        }
        int (*payloadEntry)(int, char **, char **, char **) = dlsym(handle, customPayloadEntry.UTF8String);
        if (!payloadEntry) {
            dlclose(handle);
            return BloomBoxFailRequest(@"liveprocess.custom_payload.symbol_missing",
                                       @"El módulo no contiene la función solicitada.");
        }
        int status = payloadEntry(argc, argv, _envp, _apple);
        BloomBoxRecordLiveProcessPhase(@"liveprocess.custom_payload.returned");
        return status;
    }
    
    NSString *inspection = appInfo[@"bloomBoxInspectorSession"];
    if ([inspection isKindOfClass:NSString.class] && inspection.length == 36 &&
        [[NSUUID alloc] initWithUUIDString:inspection]) {
        setenv("BB_INSPECTOR_SESSION", inspection.UTF8String, 1);
    }
    NSLog(@"[BloomBox] LiveProcess guest request received (details redacted).");
    // Set LiveContainer's home path
    if (getenv("HOME")) setenv("LP_HOME_PATH", getenv("HOME"), 1);
    const char *overrideHomePath = [appInfo[@"lcHomePath"] fileSystemRepresentation];
    if(overrideHomePath) setenv("LC_HOME_PATH", overrideHomePath, 1);
    // Pass selected app info to user defaults
    NSUserDefaults *lcUserDefaults = NSUserDefaults.standardUserDefaults;
    [lcUserDefaults setObject:appInfo[@"hostUrlScheme"] forKey:@"hostUrlScheme"];
    [lcUserDefaults setObject:appInfo[@"launchAppUrlScheme"] forKey:@"launchAppUrlScheme"];
    [lcUserDefaults setObject:appInfo[@"selected"] forKey:@"selected"];
    [lcUserDefaults setObject:appInfo[@"selectedContainer"] forKey:@"selectedContainer"];
    [lcUserDefaults removeObjectForKey:@"CGPendingFolders"];

    
    BOOL access = NO;
    id suppliedBookmarks = appInfo[@"bookmarks"];
    if (suppliedBookmarks && ![suppliedBookmarks isKindOfClass:[NSArray class]]) {
        return BloomBoxFailRequest(@"liveprocess.bookmarks.invalid_format",
                                   @"El acceso a los datos privados no tiene un formato válido.");
    }
    NSArray<NSData *> *bookmarks = suppliedBookmarks ?: @[];
    NSMutableArray<NSURL *> *bookmarkedUrls = [NSMutableArray array];
    // Optional shares must never prevent a guest from starting.
    NSDictionary *folders = appInfo[@"CGFolders"];
    if ([folders isKindOfClass:NSDictionary.class] && folders.count <= 24) {
        NSMutableDictionary *activeFolders = [NSMutableDictionary dictionary];
        for (NSString *name in folders) {
            NSDictionary *entry = folders[name];
            if (![entry isKindOfClass:NSDictionary.class] ||
                ![entry[@"token"] isKindOfClass:NSData.class] ||
                ![@[@"read",@"write"] containsObject:entry[@"mode"]]) continue;
            BOOL stale = NO;
            NSURL *url = [NSURL URLByResolvingBookmarkData:entry[@"token"] options:0
                relativeToURL:nil bookmarkDataIsStale:&stale error:nil];
            if (!url || stale) continue;
            BOOL opened = [url startAccessingSecurityScopedResource];
            if (opened) [bookmarkedUrls addObject:url];
            if (opened || [NSFileManager.defaultManager fileExistsAtPath:url.path])
                activeFolders[name] = entry[@"mode"];
        }
        [lcUserDefaults setObject:activeFolders forKey:@"CGPendingFolders"];
    }
    for (NSData *bookmark in bookmarks) {
        if (![bookmark isKindOfClass:[NSData class]]) {
            return BloomBoxFailRequest(@"liveprocess.bookmarks.invalid_entry",
                                       @"Una autorización de acceso privado no es válida.");
        }
        BOOL isStale = NO;
        NSError *error = nil;
        NSURL *scopedURL = [NSURL URLByResolvingBookmarkData:bookmark options:0
            relativeToURL:nil bookmarkDataIsStale:&isStale error:&error];
        // A private bundle needs a valid bookmark before the guest's main()
        // can initialize. Otherwise it may silently return code 0.
        if (!scopedURL) {
            NSString *description = [NSString stringWithFormat:
                @"LiveProcess no pudo resolver el acceso privado (%@). Puedes probar 'Allow Private Data access from LiveProcess' en Ajustes de desarrollador de BloomBox.",
                error.localizedDescription ?: @"bookmark inválido"];
            BloomBoxRecordLiveProcessPhase(@"liveprocess.private_bookmark.invalid");
            NSLog(@"[BloomBox] %@", description);
            NSError *launchError = [NSError errorWithDomain:@"BloomBox.LiveProcess"
                code:103 userInfo:@{NSLocalizedDescriptionKey:description}];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(100 * NSEC_PER_MSEC)),
                dispatch_get_main_queue(), ^{
                    [LiveProcessHandler.extensionContext cancelRequestWithError:launchError];
                    exit(1);
                });
            CFRunLoopRun();
            return 1;
        }
        BOOL started = [scopedURL startAccessingSecurityScopedResource];
        access = access || started;
        [bookmarkedUrls addObject:scopedURL];
        if (!started && [appInfo[@"privateGuest"] boolValue] &&
            ![NSFileManager.defaultManager fileExistsAtPath:scopedURL.path]) {
            NSString *description = [NSString stringWithFormat:
                @"LiveProcess no tiene permiso para acceder a %@. Prueba la opción de acceso a datos privados en Ajustes de desarrollador de BloomBox.",
                scopedURL.lastPathComponent];
            BloomBoxRecordLiveProcessPhase(@"liveprocess.private_access.denied");
            NSLog(@"[BloomBox] %@", description);
            NSError *launchError = [NSError errorWithDomain:@"BloomBox.LiveProcess"
                code:104 userInfo:@{NSLocalizedDescriptionKey:description}];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(100 * NSEC_PER_MSEC)),
                dispatch_get_main_queue(), ^{
                    [LiveProcessHandler.extensionContext cancelRequestWithError:launchError];
                    exit(1);
                });
            CFRunLoopRun();
            return 1;
        }
    }
    NSLog(@"[BloomBox] LiveProcess: private=%@, scopedBookmarks=%lu, accessGranted=%@",
        [appInfo[@"privateGuest"] boolValue] ? @"YES" : @"NO",
        (unsigned long)bookmarkedUrls.count, access ? @"YES" : @"NO");
    
    if ([appInfo[@"selected"] isEqualToString:@"builtinSideStore"]) {
        if(access && bookmarkedUrls.count > 0) {
            [lcUserDefaults setObject:bookmarkedUrls.firstObject.path forKey:@"specifiedSideStoreContainerPath"];
        }
        NSXPCListenerEndpoint* endpoint = appInfo[@"endpoint"];

        NSXPCConnection* connection = [[NSXPCConnection alloc] initWithListenerEndpoint:endpoint];
        connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(RefreshServer)];
        connection.interruptionHandler = ^{
            NSLog(@"interrupted!!!");
        };
        
        [connection activate];
        
        NSObject<RefreshServer>* proxy = [connection remoteObjectProxy];
        LiveProcessSideStoreHandler.shared.server = proxy;
        LiveProcessSideStoreHandler.shared.connection = connection;
        
    }

    
    // Unlike the SwiftUI host, this extension continues in the guest's
    // foreground process, where GameController effects may be allowed.
    // Do not enable the agent without an explicit validated profile snapshot.
    id nikaidoGuestProfile = appInfo[@"bloomBoxNikaidoGuestV1"];
    if ([nikaidoGuestProfile isKindOfClass:NSDictionary.class]) {
        BloomBoxNikaidoGuestStart((NSDictionary *)nikaidoGuestProfile);
    }
    BloomBoxRecordLiveProcessPhase(@"liveprocess.guest_boot.started");
    int exitCode = LiveContainerMain(argc, argv);
    BloomBoxRecordLiveProcessPhase(@"liveprocess.guest_boot.returned");
    return exitCode;
}

// this is our fake UIApplicationMain called from _xpc_objc_uimain (xpc_main)
__attribute__((visibility("default")))
int UIApplicationMain(int argc, char * argv[], NSString * principalClassName, NSString * delegateClassName) {
    return LiveProcessMain(argc, argv);
}

// NSExtensionMain will load UIKit and call UIApplicationMain, so we need to redirect it to our fake one
static void* (*orig_dlopen)(void* dyldApiInstancePtr, const char* path, int mode);
static void* hook_dlopen(void* dyldApiInstancePtr, const char* path, int mode) {
    const char *UIKitFrameworkPath = "/System/Library/Frameworks/UIKit.framework/UIKit";
    if(path && !strncmp(path, UIKitFrameworkPath, strlen(UIKitFrameworkPath))) {
        // switch back to original dlopen
        performHookDyldApi("dlopen", 2, (void**)&orig_dlopen, orig_dlopen);
        // FIXME: may be incompatible with jailbreak tweaks?
        return RTLD_MAIN_ONLY;
    } else {
        __attribute__((musttail)) return orig_dlopen(dyldApiInstancePtr, path, mode);
    }
}

// Extension entry point. Preserve BloomBox JIT hooks for standard LiveProcess runs;
// dispatch guest helper processes only when the upstream plug-in service exists.
extern int LivePlugInMain(int argc, char *argv[], char *envp[], char *apple[]);
int NSExtensionMain(int argc, char *argv[], char *envp[], char *apple[]) {
    xpc_object_t properties = launch_copy_extension_properties_for_pid(getpid());
    if (properties && xpc_get_type(properties) == XPC_TYPE_DICTIONARY) {
        pid_t expectedHostPID = (pid_t)xpc_dictionary_get_int64(properties, "XPCExtensionHostPID");
        if (expectedHostPID > 0) {
            NSString *service = LCLivePlugInServiceName(LCSharedUtils.appGroupID, expectedHostPID);
            mach_port_t port = MACH_PORT_NULL;
            kern_return_t status = bootstrap_look_up(bootstrap_port, service.UTF8String, &port);
            if (status == KERN_SUCCESS && MACH_PORT_VALID(port)) {
                mach_port_deallocate(mach_task_self(), port);
                return LivePlugInMain(argc, argv, envp, apple);
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
    method_setImplementation(class_getInstanceMethod(NSClassFromString(@"NSXPCDecoder"), @selector(_validateAllowedClass:forKey:allowingInvocations:)), (IMP)hook_do_nothing);
#pragma clang diagnostic pop
    // hook dlopen UIKit
    performHookDyldApi("dlopen", 2, (void**)&orig_dlopen, hook_dlopen);
    // call the real one
    _envp = envp;
    _apple = apple;
    int (*orig_NSExtensionMain)(int argc, char * argv[]) = dlsym(RTLD_NEXT, "NSExtensionMain");
    return orig_NSExtensionMain(argc, argv);
}
