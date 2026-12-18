#pragma once
#include "archive.h"
#include "archive_entry.h"
#include <fcntl.h>
#include <errno.h>
#ifdef __linux__
#include <sys/syscall.h>
#include <linux/fs.h>
#endif

static const mode_t BBFileMask = AE_IFMT;
static const mode_t BBRegular = AE_IFREG;
static const mode_t BBDirectory = AE_IFDIR;

// Pin the checked destination directory. An existing name (including an empty
// directory or a dangling link) must never be replaced, even during a race.
static inline int BBPublishDownload(const char *source, int directory, const char *name) {
#ifdef __APPLE__
    return renameatx_np(AT_FDCWD, source, directory, name, RENAME_EXCL);
#elif defined(__linux__)
    return syscall(SYS_renameat2, AT_FDCWD, source, directory, name, RENAME_NOREPLACE);
#else
    errno = ENOTSUP;
    return -1;
#endif
}
