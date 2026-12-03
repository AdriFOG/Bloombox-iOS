#import "unarchive.h"
#include <string.h>

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 4) return 2;
        NSProgress *progress = [NSProgress progressWithTotalUnitCount:0];
        if (strcmp(argv[3], "cancel") == 0) [progress cancel];
        return extract([NSString stringWithUTF8String:argv[1]],
                       [NSString stringWithUTF8String:argv[2]], progress);
    }
}
