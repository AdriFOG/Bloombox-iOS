#pragma once
#import <Foundation/Foundation.h>

static inline BOOL CGEnabled(NSDictionary *info) {
    id value = info[@"containerGuardEnabled"];
    return ![value isKindOfClass:NSNumber.class] ||
           CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() || [value boolValue];
}

NSString *CGNamespace(NSString *identifier);
BOOL CGInstall(NSString *home, NSString *bundle, NSString *group,
               NSString *extensionParent, NSString *translator,
               NSString *scope, NSString *loader);
