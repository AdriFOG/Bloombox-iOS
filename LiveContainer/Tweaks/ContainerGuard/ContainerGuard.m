#import "ContainerGuard.h"
#import "CGPaths.h"
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <errno.h>
#if __has_include(<UIKit/UIKit.h>)
#import <UIKit/UIKit.h>
#endif

static NSString *profile;
static NSString *trustedLoader;

NSString *CGCurrentScope(void) { return profile; }

NSString *CGNamespace(NSString *identifier) {
    if (!identifier.length) return nil;
    NSData *input = [identifier dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(input.bytes, (CC_LONG)input.length, digest);
    NSMutableString *name = [NSMutableString stringWithString:@"lc.guard."];
    for (size_t i=0; i<sizeof digest; i++) [name appendFormat:@"%02x", digest[i]];
    return [name copy];
}

static BOOL visible(NSString *path) {
    return path && CGVisible(path.fileSystemRepresentation);
}
static void missing(NSError **error) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain
        code:NSFileReadNoSuchFileError userInfo:@{NSUnderlyingErrorKey:
        [NSError errorWithDomain:NSPOSIXErrorDomain code:ENOENT userInfo:nil]}];
    errno = ENOENT;
}

// Keep enumeration lazy and prune denied directories before the next step.
@interface CGEnumerator : NSDirectoryEnumerator
@property(nonatomic,strong) NSDirectoryEnumerator *source;
@property(nonatomic,copy) NSString *root;
@end
@implementation CGEnumerator
- (id)nextObject {
    for (id item; (item = [self.source nextObject]); ) {
        NSString *path = [item isKindOfClass:NSURL.class] ? [item path] :
                         [self.root stringByAppendingPathComponent:item];
        if (visible(path)) return item;
        [self.source skipDescendants];
    }
    return nil;
}
- (void)skipDescendants { [self.source skipDescendants]; }
- (void)skipDescendents { [self.source skipDescendants]; }
- (NSUInteger)level { return self.source.level; }
- (NSDictionary *)fileAttributes { return self.source.fileAttributes; }
- (NSDictionary *)directoryAttributes { return self.source.directoryAttributes; }
@end
static NSDirectoryEnumerator *filtered(NSDirectoryEnumerator *source, NSString *path) {
    if (!source) return nil;
    CGEnumerator *result = [CGEnumerator new];
    result.source = source;
    result.root = path;
    return result;
}

// Foundation operations may never call an imported libc function in the
// guest image. Apply the same destination checks to these high-level APIs.
static BOOL mayChange(NSString *path, NSError **error) {
    if (path && CGMayWrite(path.fileSystemRepresentation)) return YES;
    if (errno == EROFS) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EROFS userInfo:nil];
    } else missing(error);
    return NO;
}
static BOOL mayChangeURL(NSURL *url, NSError **error) {
    return !url.isFileURL || mayChange(url.path,error);
}

@implementation NSFileManager (LCContainerGuard)
- (BOOL)lcg_fileExistsAtPath:(NSString *)path {
    if (!visible(path)) { errno = ENOENT; return NO; }
    return [self lcg_fileExistsAtPath:path];
}
- (BOOL)lcg_fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDir {
    if (!visible(path)) { if (isDir) *isDir = NO; errno = ENOENT; return NO; }
    return [self lcg_fileExistsAtPath:path isDirectory:isDir];
}
- (NSArray *)lcg_contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    if (!visible(path)) { missing(error); return nil; }
    path = path.stringByResolvingSymlinksInPath;
    NSArray *items = [self lcg_contentsOfDirectoryAtPath:path error:error];
    return [items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *item, NSDictionary *bindings) {
        return visible([path stringByAppendingPathComponent:item]);
    }]];
}
- (NSArray *)lcg_contentsOfDirectoryAtURL:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys
                                 options:(NSDirectoryEnumerationOptions)options error:(NSError **)error {
    // Only the host's own loader may obtain its startup list. The guest never
    // inherits a thread-wide exception while a tweak's initializer executes.
    if (url.isFileURL && !visible(url.path)) {
        Dl_info image = {0};
        if (trustedLoader && dladdr(__builtin_return_address(0), &image) && image.dli_fname &&
            [trustedLoader isEqualToString:[@(image.dli_fname) stringByResolvingSymlinksInPath]]) {
            return [self lcg_contentsOfDirectoryAtURL:url includingPropertiesForKeys:keys options:options error:error];
        }
        missing(error); return nil;
    }
    // The URL enumerator does not descend into a symlink used as the
    // directory itself. Check it first, then enumerate its canonical target.
    if (url.isFileURL) url = url.URLByResolvingSymlinksInPath;
    NSArray *items = [self lcg_contentsOfDirectoryAtURL:url includingPropertiesForKeys:keys options:options error:error];
    return [items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSURL *item, NSDictionary *bindings) {
        return !item.isFileURL || visible(item.path);
    }]];
}
- (NSDirectoryEnumerator *)lcg_enumeratorAtPath:(NSString *)path {
    if (!visible(path)) { errno = ENOENT; return nil; }
    path = path.stringByResolvingSymlinksInPath;
    return filtered([self lcg_enumeratorAtPath:path], path);
}
- (NSDirectoryEnumerator *)lcg_enumeratorAtURL:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys
                                      options:(NSDirectoryEnumerationOptions)options
                                 errorHandler:(BOOL (^)(NSURL *, NSError *))handler {
    if (url.isFileURL && !visible(url.path)) { errno = ENOENT; return nil; }
    if (url.isFileURL) url = url.URLByResolvingSymlinksInPath;
    BOOL (^safeHandler)(NSURL *, NSError *) = nil;
    if (handler) safeHandler = ^BOOL(NSURL *item, NSError *error) {
        return !visible(item.path) || handler(item, error);
    };
    return filtered([self lcg_enumeratorAtURL:url includingPropertiesForKeys:keys options:options
                                errorHandler:safeHandler], url.path);
}
- (BOOL)lcg_isWritableFileAtPath:(NSString *)path {
    return mayChange(path,NULL) && [self lcg_isWritableFileAtPath:path];
}
- (BOOL)lcg_isDeletableFileAtPath:(NSString *)path {
    return mayChange(path,NULL) && [self lcg_isDeletableFileAtPath:path];
}
- (BOOL)lcg_createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attrs {
    return mayChange(path,NULL) && [self lcg_createFileAtPath:path contents:data attributes:attrs];
}
- (BOOL)lcg_setAttributes:(NSDictionary *)attrs ofItemAtPath:(NSString *)path error:(NSError **)error {
    return mayChange(path,error) && [self lcg_setAttributes:attrs ofItemAtPath:path error:error];
}
- (BOOL)lcg_replaceItemAtURL:(NSURL *)dst withItemAtURL:(NSURL *)src backupItemName:(NSString *)backup
                       options:(NSFileManagerItemReplacementOptions)opts resultingItemURL:(NSURL **)out error:(NSError **)error {
    if (!mayChangeURL(dst,error) || !mayChangeURL(src,error)) return NO;
    return [self lcg_replaceItemAtURL:dst withItemAtURL:src backupItemName:backup options:opts resultingItemURL:out error:error];
}
- (BOOL)lcg_removeItemAtPath:(NSString *)path error:(NSError **)err {
    return mayChange(path,err) && [self lcg_removeItemAtPath:path error:err];
}
- (BOOL)lcg_createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)recursive attributes:(NSDictionary *)attrs error:(NSError **)err {
    return mayChange(path,err) && [self lcg_createDirectoryAtPath:path withIntermediateDirectories:recursive attributes:attrs error:err];
}
- (BOOL)lcg_moveItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    return mayChange(src,err) && mayChange(dst,err) && [self lcg_moveItemAtPath:src toPath:dst error:err];
}
- (BOOL)lcg_copyItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    return visible(src) && mayChange(dst,err) && [self lcg_copyItemAtPath:src toPath:dst error:err];
}
- (BOOL)lcg_linkItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    return mayChange(src,err) && mayChange(dst,err) && [self lcg_linkItemAtPath:src toPath:dst error:err];
}
- (BOOL)lcg_removeItemAtURL:(NSURL *)path error:(NSError **)err {
    return mayChangeURL(path,err) && [self lcg_removeItemAtURL:path error:err];
}
- (BOOL)lcg_createDirectoryAtURL:(NSURL *)path withIntermediateDirectories:(BOOL)recursive attributes:(NSDictionary *)attrs error:(NSError **)err {
    return mayChangeURL(path,err) && [self lcg_createDirectoryAtURL:path withIntermediateDirectories:recursive attributes:attrs error:err];
}
- (BOOL)lcg_moveItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)err {
    return mayChangeURL(src,err) && mayChangeURL(dst,err) && [self lcg_moveItemAtURL:src toURL:dst error:err];
}
- (BOOL)lcg_copyItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)err {
    return (!src.isFileURL || visible(src.path)) && mayChangeURL(dst,err) && [self lcg_copyItemAtURL:src toURL:dst error:err];
}
- (BOOL)lcg_linkItemAtURL:(NSURL *)src toURL:(NSURL *)dst error:(NSError **)err {
    return mayChangeURL(src,err) && mayChangeURL(dst,err) && [self lcg_linkItemAtURL:src toURL:dst error:err];
}
@end

@implementation NSData (LCGuardWrites)
- (BOOL)lcg_writeToFile:(NSString *)path atomically:(BOOL)atomic {
    return mayChange(path,NULL) && [self lcg_writeToFile:path atomically:atomic];
}
- (BOOL)lcg_writeToFile:(NSString *)path options:(NSDataWritingOptions)options error:(NSError **)err {
    return mayChange(path,err) && [self lcg_writeToFile:path options:options error:err];
}
- (BOOL)lcg_writeToURL:(NSURL *)path atomically:(BOOL)atomic {
    return mayChangeURL(path,NULL) && [self lcg_writeToURL:path atomically:atomic];
}
- (BOOL)lcg_writeToURL:(NSURL *)path options:(NSDataWritingOptions)options error:(NSError **)err {
    return mayChangeURL(path,err) && [self lcg_writeToURL:path options:options error:err];
}
@end

@implementation NSString (LCGuardWrites)
- (BOOL)lcg_writeToFile:(NSString *)path atomically:(BOOL)atomic encoding:(NSStringEncoding)enc error:(NSError **)err {
    return mayChange(path,err) && [self lcg_writeToFile:path atomically:atomic encoding:enc error:err];
}
- (BOOL)lcg_writeToURL:(NSURL *)path atomically:(BOOL)atomic encoding:(NSStringEncoding)enc error:(NSError **)err {
    return mayChangeURL(path,err) && [self lcg_writeToURL:path atomically:atomic encoding:enc error:err];
}
@end

static NSString *suiteName(NSString *name) {
    if (!name.length) return name;
    return [profile stringByAppendingFormat:@".%@", CGNamespace(name)];
}
@interface NSUserDefaults (LCContainerGuard)
- (instancetype)lcg_initWithSuiteName:(NSString *)name __attribute__((objc_method_family(init)));
@end
@implementation NSUserDefaults (LCContainerGuard)
- (instancetype)lcg_initWithSuiteName:(NSString *)name {
    return [self lcg_initWithSuiteName:suiteName(name)];
}
- (void)lcg_addSuiteNamed:(NSString *)name { [self lcg_addSuiteNamed:suiteName(name)]; }
- (void)lcg_removeSuiteNamed:(NSString *)name { [self lcg_removeSuiteNamed:suiteName(name)]; }
@end

#if __has_include(<UIKit/UIKit.h>)
@implementation UIPasteboard (LCContainerGuard)
+ (UIPasteboard *)lcg_generalPasteboard {
    return [self lcg_pasteboardWithName:[profile stringByAppendingString:@".clipboard"] create:YES];
}
+ (UIPasteboard *)lcg_pasteboardWithName:(NSString *)name create:(BOOL)create {
    if ([name isEqualToString:UIPasteboardNameGeneral])
        return [self lcg_pasteboardWithName:[profile stringByAppendingString:@".clipboard"] create:create];
    return [self lcg_pasteboardWithName:suiteName(name) create:create];
}
+ (void)lcg_removePasteboardWithName:(NSString *)name {
    [self lcg_removePasteboardWithName:suiteName(name)];
}
@end
#endif

static BOOL exchange(Class cls, SEL original, SEL hook) {
    Method a = class_getInstanceMethod(cls, original);
    Method b = class_getInstanceMethod(cls, hook);
    if (!a || !b) return NO;
    method_exchangeImplementations(a, b);
    return YES;
}

BOOL CGInstall(NSString *home, NSString *bundle, NSString *group,
               NSString *extensionParent, NSString *translator,
               NSString *scope, NSString *loader) {
    if (profile || !scope.length) return NO;
    NSString *parentGroup = [extensionParent stringByAppendingPathComponent:@"LCAppGroup"];
    trustedLoader = [loader stringByResolvingSymlinksInPath];
    if (!CGStartPaths(getenv("LC_HOME_PATH"), getenv("LP_HOME_PATH"), group.fileSystemRepresentation,
                      home.fileSystemRepresentation, bundle.fileSystemRepresentation,
                      parentGroup.fileSystemRepresentation, translator.fileSystemRepresentation)) return NO;
    profile = scope;
#define INSTALL(cls, method) if (!exchange(cls, @selector(method), @selector(lcg_ ## method))) return NO
    INSTALL(NSFileManager.class, fileExistsAtPath:);
    INSTALL(NSFileManager.class, fileExistsAtPath:isDirectory:);
    INSTALL(NSFileManager.class, contentsOfDirectoryAtPath:error:);
    INSTALL(NSFileManager.class, contentsOfDirectoryAtURL:includingPropertiesForKeys:options:error:);
    INSTALL(NSFileManager.class, enumeratorAtPath:);
    INSTALL(NSFileManager.class, enumeratorAtURL:includingPropertiesForKeys:options:errorHandler:);
    if (CGHasFolders()) {
        INSTALL(NSFileManager.class, isWritableFileAtPath:);
        INSTALL(NSFileManager.class, isDeletableFileAtPath:);
        INSTALL(NSFileManager.class, createFileAtPath:contents:attributes:);
        INSTALL(NSFileManager.class, setAttributes:ofItemAtPath:error:);
        INSTALL(NSFileManager.class, replaceItemAtURL:withItemAtURL:backupItemName:options:resultingItemURL:error:);
        INSTALL(NSFileManager.class, removeItemAtPath:error:);
        INSTALL(NSFileManager.class, createDirectoryAtPath:withIntermediateDirectories:attributes:error:);
        INSTALL(NSFileManager.class, moveItemAtPath:toPath:error:);
        INSTALL(NSFileManager.class, copyItemAtPath:toPath:error:);
        INSTALL(NSFileManager.class, linkItemAtPath:toPath:error:);
        INSTALL(NSFileManager.class, removeItemAtURL:error:);
        INSTALL(NSFileManager.class, createDirectoryAtURL:withIntermediateDirectories:attributes:error:);
        INSTALL(NSFileManager.class, moveItemAtURL:toURL:error:);
        INSTALL(NSFileManager.class, copyItemAtURL:toURL:error:);
        INSTALL(NSFileManager.class, linkItemAtURL:toURL:error:);
        INSTALL(NSData.class, writeToFile:atomically:);
        INSTALL(NSData.class, writeToFile:options:error:);
        INSTALL(NSData.class, writeToURL:atomically:);
        INSTALL(NSData.class, writeToURL:options:error:);
        INSTALL(NSString.class, writeToFile:atomically:encoding:error:);
        INSTALL(NSString.class, writeToURL:atomically:encoding:error:);
    }
    INSTALL(NSUserDefaults.class, initWithSuiteName:);
    INSTALL(NSUserDefaults.class, addSuiteNamed:);
    INSTALL(NSUserDefaults.class, removeSuiteNamed:);
#if __has_include(<UIKit/UIKit.h>)
    Class board = object_getClass(UIPasteboard.class);
    INSTALL(board, pasteboardWithName:create:);
    INSTALL(board, removePasteboardWithName:);
    INSTALL(board, generalPasteboard);
#endif
#undef INSTALL
    return YES;
}
