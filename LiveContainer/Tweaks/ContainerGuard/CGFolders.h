#pragma once
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>
#include <errno.h>
#include <stdlib.h>
#include <limits.h>

// Shared by the launcher and LiveProcess. A guest's own plist is not an
// authority for folder grants. Store only host-relative, user-selected paths.
static inline NSString *CGFolderKey(NSString *app, NSString *container) {
    if (!app.length || !container.length) return nil;
    return [NSString stringWithFormat:@"CGFolders.v1.%lu.%@.%@",
            (unsigned long)app.length, app, container];
}
static inline NSString *CGFolderTarget(NSString *documents, NSString *relative) {
    if (![relative isKindOfClass:NSString.class] || !documents.isAbsolutePath ||
        relative.length > 210 || [relative rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    NSArray *parts = [relative componentsSeparatedByString:@"/"];
    if (![@[@"ROMs", @"BIOS", @"Saves", @"BloomBox Files", @"Manzana Files"] containsObject:parts.firstObject]) return nil;
    NSString *target = documents;
    struct stat st;
    // A scoped bookmark may not expose ancestor metadata to LiveProcess.
    // Require the final canonical path to match every selected component.
    for (NSString *part in parts) {
        if (!part.length || [part hasPrefix:@"."]) return nil;
        target = [target stringByAppendingPathComponent:part];
        if (lstat(target.fileSystemRepresentation, &st)) {
            if (errno != EACCES && errno != EPERM) return nil;
        } else if (!S_ISDIR(st.st_mode)) return nil;
    }
    char resolved[PATH_MAX], base[PATH_MAX];
    if (!realpath(target.fileSystemRepresentation, resolved) ||
        stat(resolved,&st) || !S_ISDIR(st.st_mode)) return nil;
    NSString *root = realpath(documents.fileSystemRepresentation,base) ? [NSString stringWithUTF8String:base] : documents;
    if ([root hasPrefix:@"/var/"]) root = [@"/private" stringByAppendingString:root];
    if (![[root stringByAppendingPathComponent:relative] isEqualToString:[NSString stringWithUTF8String:resolved]]) return nil;
    return target;
}
static inline NSDictionary *CGValidFolders(NSString *documents, NSDictionary *raw) {
    if (![raw isKindOfClass:NSDictionary.class] || raw.count > 24) return @{};
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *name in raw) {
        id mode = raw[name];
        if (![@[@"read", @"write"] containsObject:mode] || !CGFolderTarget(documents, name)) continue;
        NSString *key = name.lowercaseString;
        for (NSString *other in out) {
            NSString *b = other.lowercaseString;
            if ([key isEqual:b] || [key hasPrefix:[b stringByAppendingString:@"/"]] ||
                [b hasPrefix:[key stringByAppendingString:@"/"]]) return @{};
        }
        out[name] = mode;
    }
    return out;
}

static inline NSString *CGFolderAlias(NSString *relative) {
    return [@"BloomBox " stringByAppendingString:
            [relative stringByReplacingOccurrencesOfString:@"/" withString:@" - "]];
}
