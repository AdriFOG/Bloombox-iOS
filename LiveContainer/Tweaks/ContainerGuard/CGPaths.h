#pragma once
#include <stdbool.h>

// Configured once, before loading the guest image. No mutable per-guest switch
// in a running process. All paths must come from bootstrap, never guest input.
bool CGStartPaths(const char *host, const char *process, const char *group,
                  const char *home, const char *bundle, const char *parentGroup,
                  const char *translator);
bool CGVisible(const char *path);
