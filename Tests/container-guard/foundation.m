#import "../../LiveContainer/Tweaks/ContainerGuard/ContainerGuard.h"
#include <assert.h>
#import "../../LiveContainer/Tweaks/ContainerGuard/CGFolders.h"
#import "../../LiveContainer/Tweaks/ContainerGuard/CGPaths.h"
int main(void) { @autoreleasepool {
    assert(CGEnabled(nil) && CGEnabled(@{}) && !CGEnabled(@{@"containerGuardEnabled": @NO}));
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *home = @(getenv("HOME_PATH"));
    NSString *root = home.stringByDeletingLastPathComponent;
    NSString *other = @(getenv("CG_OTHER"));
    assert([fm fileExistsAtPath:other]);
    NSString *docs = [@(getenv("HOST_PATH")) stringByAppendingPathComponent:@"Documents"];
    NSDictionary *valid = CGValidFolders(docs,@{@"ROMs/GBA":@"read", @"Saves":@"write",
        @"ROMs/GBA/escape":@"write", @"ROMs/../Data":@"read", @"Data":@"read"});
    assert(valid.count==2);
    if (getenv("CG_GRANTS")) {
        for (NSString *name in valid)
            assert(CGAddFolder(getenv("HOST_PATH"),CGFolderTarget(docs,name).fileSystemRepresentation,[valid[name] isEqual:@"write"]));
    }
    assert(CGInstall(home, @(getenv("BUNDLE_PATH")), @(getenv("GROUP_PATH")), nil, nil, CGNamespace(@"A"), nil));
    assert(![fm fileExistsAtPath:other]);
    assert([fm fileExistsAtPath:home]);
    NSError *error = nil;
    assert(![fm contentsOfDirectoryAtPath:other.stringByDeletingLastPathComponent error:&error]);
    assert(error.code == NSFileReadNoSuchFileError);
    NSString *rom = [home stringByAppendingPathComponent:@"Documents/BloomBox ROMs - GBA/game"];
    NSString *save = [home stringByAppendingPathComponent:@"Documents/BloomBox Saves/test"];
    if (getenv("CG_GRANTS")) {
        assert([fm fileExistsAtPath:rom]);
        assert(![fm removeItemAtPath:rom error:nil]);
        assert(![fm moveItemAtPath:rom toPath:save error:nil]);
        NSData *bytes = [@"test" dataUsingEncoding:NSUTF8StringEncoding];
        assert(![bytes writeToFile:rom atomically:YES]);
        assert([bytes writeToFile:save atomically:YES]);
        assert(![fm copyItemAtPath:save toPath:[rom stringByAppendingString:@"2"] error:nil]);
        assert([fm removeItemAtPath:save error:nil]);
    } else assert(![fm fileExistsAtPath:rom]);
    NSArray *entries = [fm contentsOfDirectoryAtPath:root error:nil];
    assert(entries.count == 1 && [entries.firstObject isEqual:@"A"]);
    error = nil;
    NSArray *urls = [fm contentsOfDirectoryAtURL:[NSURL fileURLWithPath:root] includingPropertiesForKeys:nil options:0 error:&error];
    NSLog(@"URL entries %@, error %@", urls, error);
    assert(urls.count == 1 && [[urls.firstObject lastPathComponent] isEqual:@"A"]);
    NSArray *walk = [fm enumeratorAtPath:root].allObjects;
    NSLog(@"Recursive entries %@",walk);
    assert([walk containsObject:@"A/tmp"]);
    assert(![walk containsObject:@"AB"] && ![walk containsObject:@"AB/secret"]);
    assert(![walk containsObject:@"A/link"]);
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"shared.demo"];
    [suite setObject:@"A" forKey:@"profile"];
    assert([[suite stringForKey:@"profile"] isEqual:@"A"]);
    [suite removeObjectForKey:@"profile"];
    puts("PASS: Foundation, recursive enumeration, suite round-trip");
} }
