#include "../../LiveContainer/Tweaks/GuestSandboxGuard/GSGPolicy.c"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static void must(int cond, const char *msg) {
    if (!cond) { fprintf(stderr, "FAIL %s\n", msg); exit(1); }
}

int main(void) {
    char tmpl[] = "/tmp/gsg-XXXXXX";
    char *root = mkdtemp(tmpl);
    must(root != NULL, "mkdtemp");
    char home[512], bundle[512], group[512], outside[512], caches[512], sibling[512];
    snprintf(home, sizeof home, "%s/guest", root);
    snprintf(bundle, sizeof bundle, "%s/Mine.app", root);
    snprintf(group, sizeof group, "%s/guest/LCAppGroup/group.test", root);
    snprintf(outside, sizeof outside, "%s/other-app", root);
    snprintf(caches, sizeof caches, "%s/Library/Caches", group);
    snprintf(sibling, sizeof sibling, "%s/guest/Documents/link", root);
    mkdir(home, 0700);
    mkdir(bundle, 0700);
    char p[512];
    snprintf(p, sizeof p, "%s/guest/LCAppGroup", root); mkdir(p, 0700);
    mkdir(group, 0700);
    snprintf(p, sizeof p, "%s/Library", group); mkdir(p, 0700);
    mkdir(caches, 0700);
    mkdir(outside, 0700);
    snprintf(p, sizeof p, "%s/guest/Documents", root); mkdir(p, 0700);

    must(GSGStartPolicy(home, bundle, group, NULL, NULL, NULL, NULL), "start");
    must(GSGPathInsideAllowed(home), "home allowed");
    must(GSGPathInsideAllowed(caches), "app group caches allowed");
    must(!GSGPathInsideAllowed(outside), "sibling denied");
    must(!GSGPathInsideAllowed("/private/var/mobile/Containers/Data/Application/OTHER"), "other uuid denied");

    must(GSGSymlinkAllowed("../Preferences", caches), "in-group relative symlink");
    must(!GSGSymlinkAllowed(outside, caches), "worse_query caches escape");
    must(!GSGSymlinkAllowed("/var/mobile/Containers/Data/Application", caches), "device containers escape");
    must(!GSGSymlinkAllowed("../../../../other-app", caches), "relative traversal");
    must(GSGSymlinkAllowed(home, "/tmp/gsg-host-owned-link"), "host-owned link path may redirect");

    must(GSGSecurityScopedPathAllowed(home), "scoped home");
    must(!GSGSecurityScopedPathAllowed("/private/var/mobile/Containers/Data/Application/OTHER/Documents"), "hotd0g other app");
    must(!GSGSecurityScopedPathAllowed("/private/var/mobile/Media/DCIM"), "hotd0g media");
    must(!GSGSecurityScopedPathAllowed("/private/var/mobile/Library/Preferences"), "hotd0g library");
    must(GSGSecurityScopedPathAllowed("/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/file"), "icloud picker");

    must(GSGDeniedLibrary("/usr/lib/system/libsystem_containermanager.dylib"), "containermanager path");
    must(!GSGDeniedLibrary("/usr/lib/system/libsystem_kernel.dylib"), "other dylib");
    must(GSGDeniedSymbol("container_query_create"), "query create");
    must(GSGDeniedSymbol("container_query_operation_set_part_domain"), "bad_query part domain");
    must(GSGDeniedSymbol("container_copy_sandbox_token"), "sandbox token");
    must(GSGDeniedSymbol("sandbox_extension_consume"), "consume");
    must(!GSGDeniedSymbol("dlopen"), "ordinary symbol");
    must(GSGDeniedMachService("com.apple.siri.VoiceShortcuts.xpc"), "voiceshortcuts");
    must(!GSGDeniedMachService("com.apple.frontboard.systemappservices"), "ordinary service");

    const char *forged = "xxxxfp:/BLOB/com.apple.mobileslideshow.PhotosFileProvider/domain/../../../../Data/Application";
    must(GSGDeniedBookmark(forged, strlen(forged)), "photos traversal bookmark");
    const char *fid = "fp:/BLOB/LocalStorage/domain/fid=12345";
    must(GSGDeniedBookmark(fid, strlen(fid)), "localstorage fid bookmark");
    const char *okbm = "ordinary bookmark without file provider";
    must(!GSGDeniedBookmark(okbm, strlen(okbm)), "ordinary bookmark");
    must(GSGDeniedFileProviderIdentifier("fp:/x/LocalStorage/d/fid=9"), "fid identifier");
    must(!GSGDeniedFileProviderIdentifier("fp:/x/com.apple.CloudDocs.iCloudDriveFileProvider/d/item"), "icloud identifier");

    const char *blob = "prefix container_query_create and com.apple.siri.VoiceShortcuts.xpc suffix";
    unsigned flags = GSGScanIndicators(blob, strlen(blob));
    must(flags & GSG_INDICATOR_CONTAINERMANAGER, "scan containermanager");
    must(flags & GSG_INDICATOR_VOICESHORTCUTS, "scan voiceshortcuts");
    must(GSGScanIndicators("hello", 5) == 0, "clean scan");

    puts("guest-sandbox-guard policy: PASS");
    return 0;
}
