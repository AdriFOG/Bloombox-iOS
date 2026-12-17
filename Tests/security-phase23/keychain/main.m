// Benign mock backend: never accesses the device keychain.
#define BLOOMBOX_KEYCHAIN_TESTING 1
#import "../../../LiveContainer/Tweaks/SecItem.m"
#include <assert.h>
static NSUInteger calls;
static OSStatus returnedStatus;
static NSDictionary *observed, *updated;
static OSStatus capture(CFDictionaryRef q) {
    calls++; observed = [(__bridge NSDictionary *)q copy];
    assert([observed[(__bridge id)kSecAttrAccessGroup] isEqual:accessGroup]);
    return returnedStatus;
}
static OSStatus add(CFDictionaryRef q, CFTypeRef *r) { return capture(q); }
static OSStatus match(CFDictionaryRef q, CFTypeRef *r) { return capture(q); }
static OSStatus update(CFDictionaryRef q, CFDictionaryRef a) {
    updated = [(__bridge NSDictionary *)a copy]; return capture(q);
}
static SecKeyRef randomKey(CFDictionaryRef q, CFErrorRef *e) {
    capture(q);
    if (e) *e = CFErrorCreate(NULL, kCFErrorDomainOSStatus, returnedStatus, NULL);
    return NULL;
}
static SecKeyRef importedKey(CFDataRef d, CFDictionaryRef q, CFErrorRef *e) { return randomKey(q, e); }
static OSStatus pair(CFDictionaryRef q, SecKeyRef *pub, SecKeyRef *priv) { return capture(q); }

int main(void) { @autoreleasepool {
    orig_SecItemAdd = add; orig_SecItemCopyMatching = match;
    orig_SecItemUpdate = update; orig_SecItemDelete = capture;
    orig_SecKeyCreateRandomKey = randomKey; orig_SecKeyCreateWithData = importedKey;
    orig_SecKeyGeneratePair = pair;
    assert(LCGuestAccessGroup(nil, @"TEAM") == nil);
    assert(LCGuestAccessGroup(@"1", @"TEAM") == nil);
    assert(LCGuestAccessGroup(@YES, @"TEAM") == nil);
    assert(LCGuestAccessGroup(@(-1), @"TEAM") == nil);
    assert(LCGuestAccessGroup(@128, @"TEAM") == nil);
    assert(LCGuestAccessGroup(@1.5, @"TEAM") == nil);
    assert(LCGuestAccessGroup(@1, nil) == nil);
    assert([LCGuestAccessGroup(@0, @"TEAM") isEqual:@"TEAM.com.kdt.livecontainer.shared"]);
    assert([LCGuestAccessGroup(@127, @"TEAM") hasSuffix:@".127"]);
    NSDictionary *input = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrAccessGroup: @"other-profile",
        (__bridge id)kSecPrivateKeyAttrs: @{(__bridge id)kSecAttrAccessGroup: @"other-private"},
        (__bridge id)kSecPublicKeyAttrs: @{(__bridge id)kSecAttrAccessGroup: @"other-public"}};
    CFDictionaryRef q = (__bridge CFDictionaryRef)input;
    for (NSString *profile in @[@"GuestA-profile1", @"GuestA-profile2", @"GuestB-profile1", @"GuestB-profile2"]) {
        accessGroup = profile; containerId = profile;
        for (NSNumber *status in @[@(errSecSuccess), @(errSecParam), @(errSecItemNotFound),
                                   @(errSecInteractionNotAllowed), @(errSecMissingEntitlement)]) {
            returnedStatus = status.intValue; calls = 0;
            assert(new_SecItemAdd(q, NULL) == returnedStatus);
            assert([observed[@"alis"] isEqual:profile]);
            assert(new_SecItemCopyMatching(q, NULL) == returnedStatus);
            assert(new_SecItemUpdate(q, q) == returnedStatus);
            assert(updated[(__bridge id)kSecAttrAccessGroup] == nil);
            assert(new_SecItemDelete(q) == returnedStatus);
            CFErrorRef error = NULL;
            assert(new_SecKeyCreateRandomKey(q, &error) == NULL);
            assert(error && CFErrorGetCode(error) == returnedStatus); CFRelease(error);
            error = NULL;
            assert(new_SecKeyCreateWithData(NULL, q, &error) == NULL);
            assert(error && CFErrorGetCode(error) == returnedStatus); CFRelease(error);
            assert(new_SecKeyGeneratePair(q, NULL, NULL) == returnedStatus);
            assert(calls == 7);
            assert([observed[(__bridge id)kSecAttrAccessGroup] isEqual:profile]);
            assert([observed[(__bridge id)kSecPrivateKeyAttrs][(__bridge id)kSecAttrAccessGroup] isEqual:profile]);
            assert([observed[(__bridge id)kSecPublicKeyAttrs][(__bridge id)kSecAttrAccessGroup] isEqual:profile]);
        }
    }
    assert([input[(__bridge id)kSecAttrAccessGroup] isEqual:@"other-profile"]);
    accessGroup = nil; calls = 0;
    assert(new_SecItemAdd(q, NULL) == errSecMissingEntitlement);
    assert(new_SecItemCopyMatching(q, NULL) == errSecMissingEntitlement);
    assert(new_SecItemUpdate(q, q) == errSecMissingEntitlement);
    assert(new_SecItemDelete(q) == errSecMissingEntitlement);
    assert(new_SecKeyGeneratePair(q, NULL, NULL) == errSecMissingEntitlement);
    CFErrorRef error = NULL;
    assert(new_SecKeyCreateRandomKey(q, &error) == NULL);
    assert(CFErrorGetCode(error) == errSecMissingEntitlement); CFRelease(error);
    assert(new_SecKeyCreateWithData(NULL, q, NULL) == NULL);
    assert(calls == 0);
    accessGroup = @"GuestA-profile1";
    assert(new_SecItemCopyMatching(NULL, NULL) == errSecParam);
    NSDictionary *malformed = @{(__bridge id)kSecPrivateKeyAttrs: @"invalid"};
    assert(new_SecKeyCreateRandomKey((__bridge CFDictionaryRef)malformed, NULL) == NULL);
    assert(calls == 0);
    accessGroup = @"shared-group-0";
    NSDictionary *password = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                              (__bridge id)kSecAttrService:@"example"};
    CFDictionaryRef login = (__bridge CFDictionaryRef)password;
    returnedStatus = errSecSuccess;
    for (NSString *scope in @[@"profileA", @"profileB"]) {
        guardScope = scope;
        containerId = scope;
        assert(new_SecItemAdd(login, NULL) == errSecSuccess);
        assert([observed[(__bridge id)kSecAttrLabel] isEqual:scope]);
        assert([observed[(__bridge id)kSecAttrService] isEqual:[scope stringByAppendingString:@".example"]]);
        assert([LCGuestResult(observed)[(__bridge id)kSecAttrService] isEqual:@"example"]);
        assert(new_SecItemCopyMatching(login, NULL) == errSecSuccess);
        assert([observed[(__bridge id)kSecAttrLabel] isEqual:scope]);
        assert(new_SecItemUpdate(login, q) == errSecSuccess);
        assert(!updated[(__bridge id)kSecAttrLabel] && !updated[(__bridge id)kSecAttrAccessGroup]);
        assert(new_SecItemDelete(q) == errSecSuccess);
        assert([observed[(__bridge id)kSecAttrLabel] isEqual:scope]);
    }
    puts("PASS: seven wrappers preserve scope, propagate errors once and deny invalid context (mocks).");
} }
