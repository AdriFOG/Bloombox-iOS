#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "Engine.h"
#import <UIKit/UIKit.h>
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) return 2;
        // platform.system() in CPython's uuid import asks UIKit for UIDevice.
        fprintf(stderr, "Testing on iOS %s\n", UIDevice.currentDevice.systemVersion.UTF8String);
        BariActive(true);
        char *reply = BariCall(argv[0], argv[1], argv[2]);
        if (!reply) return 3;
        puts(reply);
        int result = strcmp(reply, "PASS Python 3.13, native modules, page, refresh");
        free(reply);
        return result != 0;
    }
}
