// BloomSign headless host transport. Reuses LiveProcess with a private listener.
// The user must explicitly request each operation; no silent UI fallback.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../LiveContainer/FoundationPrivate.h"
#import "../LiveContainer/LCSharedUtils.h"
#import "XPCServer.h"
#import <fcntl.h>
#import <sys/file.h>
#import <unistd.h>
#import <math.h>

@interface BloomSignNativeHost : NSObject <RefreshServer>
@property(nonatomic, strong) NSXPCListener *listener;
@property(nonatomic, strong) NSXPCConnection *connection;
@property(nonatomic, strong) NSExtension *extension;
@property(nonatomic, copy) NSString *operation;
@property(nonatomic, copy) void (^progress)(double);
@property(nonatomic, copy) void (^completion)(NSString *);
@property(nonatomic) BOOL launched;
@property(nonatomic) BOOL sent;
@property(nonatomic) BOOL done;
@property(nonatomic) int lockFD;
+ (void)run:(NSString *)operation progress:(void (^)(double))progress completion:(void (^)(NSString *))completion;
@end

@implementation BloomSignNativeHost
static BloomSignNativeHost *active = nil;

+ (void)run:(NSString *)operation progress:(void (^)(double))progress completion:(void (^)(NSString *))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (active) { completion(@"busy"); return; }
        BOOL permitted = [operation isEqualToString:@"refresh"] || [operation isEqualToString:@"configure"] ||
            [operation isEqualToString:@"account-check"] || [operation isEqualToString:@"account-signout"];
        for (NSString *prefix in @[@"inventory:", @"sources:", @"source-add:", @"source-remove:", @"pairing:", @"install:", @"manage:"]) {
            if ([operation hasPrefix:prefix] && [[NSUUID alloc] initWithUUIDString:[operation substringFromIndex:prefix.length]]) {
                permitted = YES;
                break;
            }
        }
        if (!permitted) {
            completion(@"unsupported"); return;
        }
        NSURL *root = [LCSharedUtils appGroupPath];
        if (!root) { completion(@"shared-container"); return; }
        NSURL *lockURL = [root URLByAppendingPathComponent:@"BloomSign-native-operation.lock"];
        int fd = open(lockURL.fileSystemRepresentation, O_CREAT | O_RDWR | O_NOFOLLOW, 0600);
        if (fd < 0) { completion(@"shared-container"); return; }
        if (flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); completion(@"busy"); return; }
        BloomSignNativeHost *session = [BloomSignNativeHost new];
        session.lockFD = fd;
        session.operation = operation;
        session.progress = progress;
        session.completion = completion;
        active = session;
        [session start];
    });
}

- (void)start {
    NSURL *host = NSBundle.mainBundle.bundleURL;
    NSURL *signer = [host URLByAppendingPathComponent:@"Frameworks/SideStoreApp.framework"];
    NSDictionary *info = [NSBundle bundleWithURL:signer].infoDictionary;
    if (![info[@"BloomSignSourceAPIVersion"] isEqual:@1]) { [self end:@"source-api-unavailable"]; return; }
    NSURL *plugin = [NSBundle.mainBundle.builtInPlugInsURL URLByAppendingPathComponent:@"LiveProcess.appex"];
    NSString *identifier = [NSBundle bundleWithURL:plugin].bundleIdentifier;
    if (!identifier.length) { [self end:@"liveprocess-unavailable"]; return; }
    NSURL *home = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *data = [home URLByAppendingPathComponent:@"SideStore" isDirectory:YES];
    NSData *bookmark = bookmarkForURL(data);
    if (!bookmark) { [self end:@"signer-container-unavailable"]; return; }
    self.listener = startAnonymousListener(self);
    if (!self.listener) { [self end:@"listener-unavailable"]; return; }
    NSError *error = nil;
    self.extension = [NSExtension extensionWithIdentifier:identifier error:&error];
    if (!self.extension) { [self end:@"liveprocess-unavailable"]; return; }
    __weak typeof(self) weakSelf = self;
    [self.extension setRequestInterruptionBlock:^(NSUUID *uuid) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"interrupted"]; });
    }];
    [self.extension setRequestCancellationBlock:^(NSUUID *uuid, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"interrupted"]; });
    }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.userInfo = @{@"selected": @"builtinSideStore", @"bookmarks": @[bookmark],
                      @"endpoint": self.listener.endpoint, @"lcHomePath": home.URLByDeletingLastPathComponent.path};
    [self.extension beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *uuid) {
        if (!uuid) dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"launch-failed"]; });
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        BloomSignNativeHost *strong = weakSelf;
        if (strong && !strong.sent) [strong end:@"launch-timeout"];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ( ([self.operation hasPrefix:@"install:"] || [self.operation hasPrefix:@"manage:"]) ? 900 : 300 ) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [weakSelf end:@"operation-timeout"];
    });
}

- (void)sendIfReady {
    if (self.done || self.sent || !self.launched || !self.connection) return;
    self.sent = YES;
    __weak typeof(self) weakSelf = self;
    id<RefreshClient> client = [self.connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf end:@"connection-failed"]; });
    }];
    [client refreshAllAppsWithIdentifier:@"BloomSignEngineV1" mangledTypeName:self.operation];
}
- (void)onConnection:(NSXPCConnection *)connection {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.done || self.connection) { [connection invalidate]; return; }
        connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(RefreshClient)];
        self.connection = connection;
        [self sendIfReady];
    });
}
- (void)finishedLaunching {
    dispatch_async(dispatch_get_main_queue(), ^{ self.launched = YES; [self sendIfReady]; });
}
- (void)updateProgress:(double)value {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.done && isfinite(value) && self.progress) self.progress(fmax(0, fmin(1, value)));
    });
}
- (void)finish:(NSString *)error {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.sent) [self end:error]; });
}
- (void)addNotificationRequest:(UNNotificationRequest *)request {
    [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:request withCompletionHandler:nil];
}
- (void)removePendingNotificationRequestsWithIdentifiers:(NSArray<NSString *> *)identifiers {
    [UNUserNotificationCenter.currentNotificationCenter removePendingNotificationRequestsWithIdentifiers:identifiers];
}
- (void)end:(NSString *)error {
    if (self.done) return;
    self.done = YES;
    [self.connection invalidate];
    [self.listener invalidate];
    // This is the dedicated extension instance opened by this operation.
    // Never kill the host app or an unrelated guest.
    [self.extension _kill:15];
    self.connection = nil;
    self.listener = nil;
    self.extension = nil;
    if (self.lockFD >= 0) { flock(self.lockFD, LOCK_UN); close(self.lockFD); self.lockFD = -1; }
    void (^completion)(NSString *) = self.completion;
    self.completion = nil;
    self.progress = nil;
    if (active == self) active = nil;
    if (completion) completion(error);
}
@end
