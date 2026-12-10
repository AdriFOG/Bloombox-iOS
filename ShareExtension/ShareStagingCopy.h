#pragma once
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdint.h>

// Destination must already exist empty in a private, protected staging folder.
// Never opens the provider's file for writing or follows its final symlink.
static inline int bb_share_copy(const char *source, const char *destination, int64_t limit) {
    int input = open(source, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (input < 0) return errno;
    struct stat before, after, target;
    int output = -1, failure = 0;
    if (fstat(input, &before) || !S_ISREG(before.st_mode) || before.st_nlink != 1 ||
        before.st_size < 0 || before.st_size > limit) { failure = EINVAL; goto done; }
    output = open(destination, O_WRONLY | O_NOFOLLOW | O_NONBLOCK);
    if (output < 0) { failure = errno; goto done; }
    if (fstat(output, &target) || !S_ISREG(target.st_mode) || target.st_nlink != 1 || target.st_size != 0 ||
        (target.st_dev == before.st_dev && target.st_ino == before.st_ino)) { failure = EINVAL; goto done; }
    char buffer[65536];
    int64_t total = 0;
    for (;;) {
        ssize_t count = read(input, buffer, sizeof(buffer));
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { failure = errno; break; }
        if (count == 0) break;
        if (count > limit - total) { failure = EFBIG; break; }
        total += count;
        ssize_t offset = 0;
        while (offset < count) {
            ssize_t written = write(output, buffer + offset, (size_t)(count - offset));
            if (written < 0 && errno == EINTR) continue;
            if (written <= 0) { failure = written < 0 ? errno : EIO; break; }
            offset += written;
        }
        if (failure) break;
    }
    if (!failure && (fstat(input, &after) || total != before.st_size || after.st_size != before.st_size ||
        after.st_mtime != before.st_mtime || after.st_ctime != before.st_ctime)) failure = EIO;
    if (!failure && fsync(output)) failure = errno;
done:
    if (output >= 0 && close(output) && !failure) failure = errno;
    close(input);
    return failure;
}
