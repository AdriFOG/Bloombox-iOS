//
//  SecItem.m
//  LiveContainer
//
//  Created by s s on 2024/11/29.
//
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#ifndef BLOOMBOX_KEYCHAIN_TESTING
#import "utils.h"
#import "ContainerGuard/ContainerGuard.h"
#import <CommonCrypto/CommonDigest.h>
#import "../../litehook/src/litehook.h"
#import "LCSharedUtils.h"
#endif

extern void* (*msHookFunction)(void *symbol, void *hook, void **old);
OSStatus (*orig_SecItemAdd)(CFDictionaryRef attributes, CFTypeRef *result) = SecItemAdd;
OSStatus (*orig_SecItemCopyMatching)(CFDictionaryRef query, CFTypeRef *result) = SecItemCopyMatching;
OSStatus (*orig_SecItemUpdate)(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) = SecItemUpdate;
OSStatus (*orig_SecItemDelete)(CFDictionaryRef query) = SecItemDelete;
SecKeyRef (*orig_SecKeyCreateRandomKey)(CFDictionaryRef parameters, CFErrorRef *error) = SecKeyCreateRandomKey;
SecKeyRef (*orig_SecKeyCreateWithData)(CFDataRef keyData, CFDictionaryRef parameters, CFErrorRef *error) = SecKeyCreateWithData;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
OSStatus (*orig_SecKeyGeneratePair)(CFDictionaryRef query, SecKeyRef *publicKey, SecKeyRef *privateKey) = SecKeyGeneratePair;
#pragma clang diagnostic pop
NSString* accessGroup = nil;
NSString* containerId = nil;
static NSString *guardScope;

// The 128 provisioned groups are reused between apps. Reserve a fixed label
// as an equality constraint even for class-wide reads, updates and deletes.
// Prefix the password primary key as well so identical logins can coexist.
static BOOL LCGuardItem(NSMutableDictionary *item, BOOL adding) {
    if (!guardScope) return YES;
    if (item[(__bridge id)kSecValuePersistentRef] || item[(__bridge id)kSecMatchItemList] ||
        item[(__bridge id)kSecUseItemList]) return NO;
    item[(__bridge id)kSecAttrLabel] = guardScope;
    for (id key in @[(__bridge id)kSecAttrService, (__bridge id)kSecAttrServer]) {
        id cls = item[(__bridge id)kSecClass];
        BOOL required = adding && ([key isEqual:(__bridge id)kSecAttrService] ?
            [cls isEqual:(__bridge id)kSecClassGenericPassword] :
            [cls isEqual:(__bridge id)kSecClassInternetPassword]);
        id value = item[key];
        if (value && ![value isKindOfClass:NSString.class]) return NO;
        if (required || value) item[key] = [guardScope stringByAppendingFormat:@".%@", value ?: @""];
    }
    return YES;
}

static id LCGuestResult(id value) {
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *items = [NSMutableArray array];
        for (id element in value) [items addObject:LCGuestResult(element)];
        return items;
    }
    if (![value isKindOfClass:NSDictionary.class]) return value;
    NSMutableDictionary *copy = [value mutableCopy];
    NSString *prefix = [guardScope stringByAppendingString:@"."];
    for (id key in @[(__bridge id)kSecAttrService, (__bridge id)kSecAttrServer]) {
        id field = copy[key];
        if ([field isKindOfClass:NSString.class] && [field hasPrefix:prefix])
            copy[key] = [field substringFromIndex:prefix.length];
    }
    [copy removeObjectForKey:(__bridge id)kSecAttrLabel];
    [copy removeObjectForKey:@"alis"];
    return copy;
}
static OSStatus LCFinishItem(OSStatus status, CFTypeRef *result) {
    if (guardScope && status == errSecSuccess && result && *result) {
        id original = CFBridgingRelease(*result);
        *result = CFBridgingRetain(LCGuestResult(original));
    }
    return status;
}

// No operation may fall back to the caller's unscoped parameters after failure.
// Nested key attributes override top-level attributes in Security.framework.
static NSMutableDictionary *LCScopedKeychainParameters(CFDictionaryRef parameters, BOOL keyAttributes) {
    if (!accessGroup.length || !parameters || CFGetTypeID(parameters) != CFDictionaryGetTypeID()) return nil;
    NSMutableDictionary *copy = [(__bridge NSDictionary *)parameters mutableCopy];
    copy[(__bridge id)kSecAttrAccessGroup] = accessGroup;
    if (!LCGuardItem(copy, NO)) return nil;
    if (keyAttributes) {
        for (id key in @[(__bridge id)kSecPrivateKeyAttrs, (__bridge id)kSecPublicKeyAttrs]) {
            id value = copy[key];
            if (value && ![value isKindOfClass:NSDictionary.class]) return nil;
            if (value) {
                NSMutableDictionary *nested = [value mutableCopy];
                nested[(__bridge id)kSecAttrAccessGroup] = accessGroup;
                if (!LCGuardItem(nested, NO)) return nil;
                copy[key] = nested;
            }
        }
    }
    return copy;
}

static OSStatus LCKeychainParameterError(void) {
    return accessGroup.length ? errSecParam : errSecMissingEntitlement;
}

static SecKeyRef LCKeychainKeyError(CFErrorRef *error) {
    if (error) *error = CFErrorCreate(kCFAllocatorDefault, kCFErrorDomainOSStatus, LCKeychainParameterError(), NULL);
    return NULL;
}

OSStatus new_SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(attributes, NO);
    if (!copy || !containerId.length) return LCKeychainParameterError();
    if (guardScope) {
        // Apply the add-time defaults to the original (unprefixed) fields.
        copy = [(__bridge NSDictionary *)attributes mutableCopy];
        copy[(__bridge id)kSecAttrAccessGroup] = accessGroup;
        if (!LCGuardItem(copy, YES)) return errSecParam;
    }
    copy[@"alis"] = containerId; // Used by the UI's per-container cleanup.
    return LCFinishItem(orig_SecItemAdd((__bridge CFDictionaryRef)copy, result), result);
}

OSStatus new_SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(query, NO);
    if (!copy) return LCKeychainParameterError();
    return LCFinishItem(orig_SecItemCopyMatching((__bridge CFDictionaryRef)copy, result), result);
}

OSStatus new_SecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(query, NO);
    if (!copy) return LCKeychainParameterError();
    if (!attributesToUpdate || CFGetTypeID(attributesToUpdate) != CFDictionaryGetTypeID()) return errSecParam;
    NSMutableDictionary *attributes = [(__bridge NSDictionary *)attributesToUpdate mutableCopy];
    if (guardScope) {
        if (!LCGuardItem(attributes, NO)) return errSecParam;
        [attributes removeObjectForKey:(__bridge id)kSecAttrLabel];
        [attributes removeObjectForKey:@"alis"];
    }
    // Access groups select items; they are not a mutable item attribute.
    [attributes removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
    return orig_SecItemUpdate((__bridge CFDictionaryRef)copy, (__bridge CFDictionaryRef)attributes);
}

OSStatus new_SecItemDelete(CFDictionaryRef query) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(query, NO);
    if (!copy) return LCKeychainParameterError();
    return orig_SecItemDelete((__bridge CFDictionaryRef)copy);
}

SecKeyRef new_SecKeyCreateRandomKey(CFDictionaryRef parameters, CFErrorRef *error) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(parameters, YES);
    if (!copy) return LCKeychainKeyError(error);
    return orig_SecKeyCreateRandomKey((__bridge CFDictionaryRef)copy, error);
}

SecKeyRef new_SecKeyCreateWithData(CFDataRef keyData, CFDictionaryRef parameters, CFErrorRef *error) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(parameters, YES);
    if (!copy) return LCKeychainKeyError(error);
    return orig_SecKeyCreateWithData(keyData, (__bridge CFDictionaryRef)copy, error);
}

OSStatus new_SecKeyGeneratePair(CFDictionaryRef parameters, SecKeyRef *publicKey, SecKeyRef *privateKey) {
    NSMutableDictionary *copy = LCScopedKeychainParameters(parameters, YES);
    if (!copy) return LCKeychainParameterError();
    return orig_SecKeyGeneratePair((__bridge CFDictionaryRef)copy, publicKey, privateKey);
}

// Missing/malformed metadata must not silently assign the legacy shared group 0.
static NSString *LCGuestAccessGroup(id index, NSString *team) {
    if (![index isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)index) == CFBooleanGetTypeID() ||
        !team.length || [index doubleValue] < 0 || [index doubleValue] > 127 ||
        [index doubleValue] != [index integerValue]) return nil;
    NSInteger group = [index integerValue];
    return group == 0 ? [team stringByAppendingString:@".com.kdt.livecontainer.shared"] :
        [NSString stringWithFormat:@"%@.com.kdt.livecontainer.shared.%ld", team, (long)group];
}

#ifndef BLOOMBOX_KEYCHAIN_TESTING
void SecItemGuestHooksInit(NSString *scope) {
    guardScope = scope;

    const char *home = getenv("HOME");
    containerId = home ? [NSString stringWithUTF8String:home].lastPathComponent : nil;
    NSDictionary *info = [NSUserDefaults guestContainerInfo];
    accessGroup = LCGuestAccessGroup(info[@"keychainGroupId"], [LCSharedUtils teamIdentifier]);
    if (!containerId.length) accessGroup = nil;
    if (accessGroup) {
        NSDictionary *query = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrAccount: @"NonExistentKey",
            (__bridge id)kSecAttrService: @"NonExistentService",
            (__bridge id)kSecAttrAccessGroup: accessGroup,
            (__bridge id)kSecReturnData: @NO
        };
        OSStatus status = orig_SecItemCopyMatching((__bridge CFDictionaryRef)query, NULL);
        if (status == errSecMissingEntitlement) accessGroup = nil;
    }
    // Install denying hooks even when the group is unavailable. Never leave the
    // guest using the host's original, unrestricted keychain calls in that case.
    if (!accessGroup) NSLog(@"[LC] Guest keychain unavailable: invalid metadata or missing entitlement.");

    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecItemAdd, new_SecItemAdd, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecItemCopyMatching, new_SecItemCopyMatching, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecItemUpdate, new_SecItemUpdate, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecItemDelete, new_SecItemDelete, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecKeyCreateRandomKey, new_SecKeyCreateRandomKey, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecKeyCreateWithData, new_SecKeyCreateWithData, nil);
    litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, SecKeyGeneratePair, new_SecKeyGeneratePair, nil);
}

#endif
