#pragma once
#import <Foundation/Foundation.h>
#include <stdbool.h>

// Always-on guest sandbox-escape guard. Independent of the ContainerGuard
// toggle: these exploits widen the host process sandbox, not just guest files.
BOOL GSGInstall(NSString *home, NSString *bundle, NSString *appGroupRoot,
                NSString *parentContainer, NSString *sharedGroupRoot,
                NSString *translator);
BOOL GSGActive(void);
BOOL GSGShouldDenyDlopen(const char *path, const void *caller);
BOOL GSGShouldHideSymbol(const char *name, const void *caller);
unsigned GSGScanGuestExecutable(NSString *path);
