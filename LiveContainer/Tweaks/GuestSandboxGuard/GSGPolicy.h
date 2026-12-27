#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Portable policy for GuestSandboxGuard. Paths come from bootstrap, never from
// the guest. Direct syscalls and unhooked APIs remain out of scope.
bool GSGStartPolicy(const char *home, const char *bundle, const char *group,
                    const char *parentGroup, const char *sharedGroup,
                    const char *tmp, const char *translator);
bool GSGPolicyActive(void);
bool GSGAddAllowedRoot(const char *path);

bool GSGPathInsideAllowed(const char *path);
bool GSGSymlinkAllowed(const char *target, const char *linkpath);
bool GSGSecurityScopedPathAllowed(const char *path);

bool GSGDeniedLibrary(const char *path);
bool GSGDeniedSymbol(const char *name);
bool GSGDeniedMachService(const char *name);
bool GSGDeniedBookmark(const void *bytes, size_t length);
bool GSGDeniedFileProviderIdentifier(const char *identifier);

// Best-effort static scan of a guest Mach-O or raw blob. Never used as the
// sole launch gate: encrypted slices and packed strings produce false negatives.
unsigned GSGScanIndicators(const void *bytes, size_t length);
#define GSG_INDICATOR_CONTAINERMANAGER 1u
#define GSG_INDICATOR_SANDBOX_TOKEN    2u
#define GSG_INDICATOR_VOICESHORTCUTS   4u
#define GSG_INDICATOR_BOOKMARK_FORGE   8u
