// BloomRuntime v1. No source, path, command, URL or arguments enter Python.
#ifndef BLOOM_RUNTIME_PYTHON_H
#define BLOOM_RUNTIME_PYTHON_H
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif
// 0 = deliberately excluded at build time, 1 = CPython adapter linked.
int BRPythonIncluded(void);
// Byte count, or -1 on any failure. Buffer is not NUL-terminated.
int BRPythonCatalog(uint8_t *output, size_t capacity);
#ifdef __cplusplus
}
#endif
#endif
