// Portable GuestSandboxGuard policy. Runtime hooks live in GuestSandboxGuard.m.
#include "GSGPolicy.h"
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef char Path[PATH_MAX];

static void copyPath(Path out, const char *in) {
    size_t n = strlen(in);
    if (n >= PATH_MAX) n = PATH_MAX - 1;
    memcpy(out, in, n);
    out[n] = 0;
}

static struct {
    Path home, bundle, group, parentGroup, sharedGroup, tmp, translator;
    Path extra[16];
    unsigned extraCount;
    bool active;
} roots;

static bool join(Path out, const char *base, const char *name) {
    int n = snprintf(out, PATH_MAX, "%s%s%s", base, !strcmp(base, "/") ? "" : "/", name);
    return n > 0 && n < PATH_MAX;
}

static bool under(const char *path, const char *root) {
    size_t n = strlen(root);
    return n && !strncmp(path, root, n) && (!path[n] || path[n] == '/');
}

static void canonicalizeVar(Path out, const char *path) {
    if (!strncmp(path, "/var/", 5) || !strcmp(path, "/var")) {
        snprintf(out, PATH_MAX, "/private%s", path);
    } else {
        copyPath(out, path);
    }
}

// Normalize ".", ".." and duplicate slashes without requiring the path to exist.
static bool normalize(Path out, const char *input) {
    if (!input || !*input) return false;
    Path absolute;
    if (input[0] == '/') {
        canonicalizeVar(absolute, input);
    } else {
        Path cwd;
        if (!getcwd(cwd, sizeof cwd)) return false;
        if (!join(absolute, cwd, input)) return false;
        Path mapped;
        canonicalizeVar(mapped, absolute);
        copyPath(absolute, mapped);
    }
    size_t n = 0;
    const char *p = absolute;
    while (*p) {
        if (*p == '/') { p++; continue; }
        size_t len = strcspn(p, "/");
        if (len == 2 && !memcmp(p, "..", 2)) {
            while (n && out[--n] != '/') {}
        } else if (len != 1 || p[0] != '.') {
            if (n + len + 2 > sizeof(Path)) return false;
            out[n++] = '/';
            memcpy(out + n, p, len);
            n += len;
        }
        p += len;
    }
    if (!n) { out[0] = '/'; n = 1; }
    out[n] = 0;
    return true;
}

static bool realOrNormalized(Path out, const char *path) {
    Path normalized;
    if (!normalize(normalized, path)) return false;
    if (realpath(normalized, out)) {
        Path mapped;
        canonicalizeVar(mapped, out);
        copyPath(out, mapped);
        return true;
    }
    copyPath(out, normalized);
    return true;
}

static bool storeRoot(Path dest, const char *path) {
    if (!path || !*path) { dest[0] = 0; return true; }
    return realOrNormalized(dest, path);
}

bool GSGStartPolicy(const char *home, const char *bundle, const char *group,
                    const char *parentGroup, const char *sharedGroup,
                    const char *tmp, const char *translator) {
    if (roots.active || !home || !*home || !bundle || !*bundle) return false;
    if (!storeRoot(roots.home, home) || !storeRoot(roots.bundle, bundle) ||
        !storeRoot(roots.group, group) || !storeRoot(roots.parentGroup, parentGroup) ||
        !storeRoot(roots.sharedGroup, sharedGroup) || !storeRoot(roots.tmp, tmp) ||
        !storeRoot(roots.translator, translator)) return false;
    roots.active = true;
    return true;
}

bool GSGPolicyActive(void) { return roots.active; }

bool GSGAddAllowedRoot(const char *path) {
    if (!roots.active || !path || !*path || roots.extraCount >= 16) return false;
    return storeRoot(roots.extra[roots.extraCount], path) && ++roots.extraCount;
}

static bool insideAllowed(const char *canonical) {
    if (under(canonical, roots.home) || under(canonical, roots.bundle)) return true;
    if (roots.group[0] && under(canonical, roots.group)) return true;
    if (roots.parentGroup[0] && under(canonical, roots.parentGroup)) return true;
    if (roots.sharedGroup[0] && under(canonical, roots.sharedGroup)) return true;
    if (roots.tmp[0] && under(canonical, roots.tmp)) return true;
    if (roots.translator[0] && under(canonical, roots.translator)) return true;
    for (unsigned i = 0; i < roots.extraCount; i++)
        if (under(canonical, roots.extra[i])) return true;
    return false;
}

bool GSGPathInsideAllowed(const char *path) {
    if (!roots.active || !path || !*path) return !roots.active;
    Path canonical;
    return realOrNormalized(canonical, path) && insideAllowed(canonical);
}

static bool resolveLinkTarget(Path out, const char *target, const char *linkpath) {
    if (!target || !*target || !linkpath || !*linkpath) return false;
    if (target[0] == '/') return realOrNormalized(out, target);
    Path linkCanon, parent;
    if (!realOrNormalized(linkCanon, linkpath)) return false;
    copyPath(parent, linkCanon);
    char *slash = strrchr(parent, '/');
    if (!slash) return false;
    if (slash == parent) parent[1] = 0;
    else *slash = 0;
    Path joined;
    return join(joined, parent, target) && realOrNormalized(out, joined);
}

bool GSGSymlinkAllowed(const char *target, const char *linkpath) {
    if (!roots.active) return true;
    if (!target || !linkpath) return false;
    Path linkCanon, targetCanon;
    if (!realOrNormalized(linkCanon, linkpath)) return false;
    // Host-owned locations outside the guest roots may keep LiveContainer's
    // own redirects (WebKit cookies, inbox). Guest-writable roots may not
    // point outside the allow list: that is the worse_query / bad_query step.
    if (!insideAllowed(linkCanon)) return true;
    if (!resolveLinkTarget(targetCanon, target, linkpath)) return false;
    return insideAllowed(targetCanon);
}

static bool hasPrefixPath(const char *path, const char *prefix) {
    Path mapped, pref;
    canonicalizeVar(mapped, path);
    canonicalizeVar(pref, prefix);
    return under(mapped, pref);
}

bool GSGSecurityScopedPathAllowed(const char *path) {
    if (!roots.active || !path || !*path) return !roots.active;
    Path canonical;
    if (!realOrNormalized(canonical, path)) return false;
    if (insideAllowed(canonical)) return true;
    // hotd0g returns extensions for these trees. Guest HOME lives under the
    // host UUID, which is already allowed above. Other UUIDs, Media and the
    // mobile Library stay denied. iCloud Drive lives in Library/Mobile Documents
    // and remains reachable for document pickers.
    if (hasPrefixPath(canonical, "/private/var/mobile/Library/Mobile Documents")) return true;
    if (hasPrefixPath(canonical, "/private/var/mobile/Containers")) return false;
    if (hasPrefixPath(canonical, "/private/var/mobile/Media")) return false;
    if (hasPrefixPath(canonical, "/private/var/mobile/Library")) return false;
    if (hasPrefixPath(canonical, "/private/var/containers")) return false;
    return true;
}

static bool containsInsensitive(const char *hay, const char *needle) {
    if (!hay || !needle || !*needle) return false;
    size_t n = strlen(needle);
    for (; *hay; hay++) {
        size_t i = 0;
        while (i < n && hay[i] && tolower((unsigned char)hay[i]) == tolower((unsigned char)needle[i])) i++;
        if (i == n) return true;
    }
    return false;
}

bool GSGDeniedLibrary(const char *path) {
    if (!path) return false;
    return containsInsensitive(path, "libsystem_containermanager");
}

bool GSGDeniedSymbol(const char *name) {
    if (!name || !*name) return false;
    if (!strncmp(name, "container_query_", 16)) return true;
    if (!strcmp(name, "container_copy_sandbox_token") ||
        !strcmp(name, "container_object_copy_sandbox_token") ||
        !strcmp(name, "sandbox_extension_consume") ||
        !strcmp(name, "sandbox_extension_issue_file") ||
        !strcmp(name, "sandbox_extension_issue_file_to_process")) return true;
    return false;
}

bool GSGDeniedMachService(const char *name) {
    if (!name || !*name) return false;
    return containsInsensitive(name, "com.apple.siri.VoiceShortcuts") ||
           containsInsensitive(name, "com.apple.siriactionsd");
}

static const void *findBytes(const void *hay, size_t hayLen, const char *needle) {
    size_t n = strlen(needle);
    if (!hay || hayLen < n) return NULL;
    const unsigned char *p = hay;
    for (size_t i = 0; i + n <= hayLen; i++)
        if (!memcmp(p + i, needle, n)) return p + i;
    return NULL;
}

bool GSGDeniedFileProviderIdentifier(const char *identifier) {
    if (!identifier) return false;
    if (strstr(identifier, "/../") || strstr(identifier, "/..") || strstr(identifier, "../")) return true;
    if (containsInsensitive(identifier, "PhotosFileProvider") && strstr(identifier, "..")) return true;
    if (containsInsensitive(identifier, "LocalStorage") && strstr(identifier, "fid=")) return true;
    return false;
}

bool GSGDeniedBookmark(const void *bytes, size_t length) {
    if (!bytes || !length) return false;
    if (findBytes(bytes, length, "fp:/")) {
        if (findBytes(bytes, length, "../") || findBytes(bytes, length, "/..")) return true;
        if (findBytes(bytes, length, "fid=")) return true;
        // Forged hotd0g bookmarks keep a valid HMAC blob while swapping the
        // provider. A traversal-free Photos identifier can still be legitimate;
        // the path check after resolve is the second gate.
    }
    const char *id = findBytes(bytes, length, "fp:/");
    if (id) {
        char buf[512];
        size_t n = length - (size_t)((const unsigned char *)id - (const unsigned char *)bytes);
        if (n >= sizeof buf) n = sizeof buf - 1;
        memcpy(buf, id, n);
        buf[n] = 0;
        if (GSGDeniedFileProviderIdentifier(buf)) return true;
    }
    return false;
}

unsigned GSGScanIndicators(const void *bytes, size_t length) {
    unsigned flags = 0;
    if (!bytes || !length) return 0;
    if (findBytes(bytes, length, "libsystem_containermanager") ||
        findBytes(bytes, length, "container_query_create") ||
        findBytes(bytes, length, "container_copy_sandbox_token"))
        flags |= GSG_INDICATOR_CONTAINERMANAGER;
    if (findBytes(bytes, length, "sandbox_extension_consume") ||
        findBytes(bytes, length, "container_query_operation_set_part"))
        flags |= GSG_INDICATOR_SANDBOX_TOKEN;
    if (findBytes(bytes, length, "com.apple.siri.VoiceShortcuts"))
        flags |= GSG_INDICATOR_VOICESHORTCUTS;
    if (findBytes(bytes, length, "resolveBookmarkData") ||
        findBytes(bytes, length, "FPSandboxingURLWrapper") ||
        findBytes(bytes, length, "PhotosFileProvider"))
        flags |= GSG_INDICATOR_BOOKMARK_FORGE;
    return flags;
}
