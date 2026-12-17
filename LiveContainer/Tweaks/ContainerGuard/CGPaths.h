#pragma once
#include <stdbool.h>

// Configured once, before loading the guest image. No mutable per-guest switch
// in a running process. All paths must come from bootstrap, never guest input.
bool CGStartPaths(const char *host, const char *process, const char *group,
                  const char *home, const char *bundle, const char *parentGroup,
                  const char *translator);
bool CGVisible(const char *path);

// Register before CGStartPaths. Grants are frozen for the process lifetime.
bool CGAddFolder(const char *host, const char *target, bool writable);
bool CGMayWrite(const char *path);
bool CGHasFolders(void);
