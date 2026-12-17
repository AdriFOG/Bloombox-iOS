#import "../../LiveContainer/Tweaks/ContainerGuard/ContainerGuard.h"
#include <assert.h>
int main(void) { @autoreleasepool {
    assert(CGEnabled(nil) && CGEnabled(@{}) && !CGEnabled(@{@"containerGuardEnabled": @NO}));
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *home = @(getenv("HOME_PATH"));
    NSString *root = home.stringByDeletingLastPathComponent;
    NSString *other = @(getenv("CG_OTHER"));
    assert([fm fileExistsAtPath:other]);
    assert(CGInstall(home, @(getenv("BUNDLE_PATH")), @(getenv("GROUP_PATH")), nil, nil, CGNamespace(@"A"), nil));
    assert(![fm fileExistsAtPath:other]);
    assert([fm fileExistsAtPath:home]);
    NSError *error = nil;
    assert(![fm contentsOfDirectoryAtPath:other.stringByDeletingLastPathComponent error:&error]);
    assert(error.code == NSFileReadNoSuchFileError);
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
