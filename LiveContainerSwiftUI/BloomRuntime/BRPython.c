#if defined(BLOOMRUNTIME_PY313) && BLOOMRUNTIME_PY313
#define PY_SSIZE_T_CLEAN
#if defined(__APPLE__)
#include <Python/Python.h>
#include <CoreFoundation/CoreFoundation.h>
#else
#include <Python.h>
#endif
#include "BRPython.h"
#include <pthread.h>
#include <limits.h>
#include <stdio.h>
#include <stdbool.h>
#include <string.h>

#if PY_MAJOR_VERSION != 3 || PY_MINOR_VERSION != 13 || defined(Py_GIL_DISABLED)
#error BloomRuntime requires a reviewed standard CPython 3.13 build
#endif

// Deliberately process-scoped. Never adopt another owner's interpreter,
// repeatedly initialize/finalize, or terminate the process on a Python error.
static pthread_once_t brOnce = PTHREAD_ONCE_INIT;
static int brReady;
static PyObject *brCatalogFunction;

static int appendPath(PyConfig *config, const char *path) {
    wchar_t *wide = Py_DecodeLocale(path, NULL);
    if (!wide) return 0;
    PyStatus status = PyWideStringList_Append(&config->module_search_paths, wide);
    PyMem_RawFree(wide);
    return !PyStatus_Exception(status);
}

static void initializeCatalog(void) {
    if (Py_IsInitialized() || strncmp(Py_GetVersion(), "3.13.", 5) != 0) return;
#if defined(__APPLE__)
    char root[PATH_MAX];
    CFURLRef resources = CFBundleCopyResourcesDirectoryURL(CFBundleGetMainBundle());
    if (!resources) return;
    CFURLRef folder = CFURLCreateCopyAppendingPathComponent(NULL, resources, CFSTR("BloomRuntime"), true);
    CFRelease(resources);
    if (!folder) return;
    Boolean ok = CFURLGetFileSystemRepresentation(folder, true, (UInt8 *)root, sizeof(root));
    CFRelease(folder);
    if (!ok) return;
    char stdlib[PATH_MAX];
    int count = snprintf(stdlib, sizeof(stdlib), "%s/lib/python3.13", root);
    if (count < 0 || (size_t)count >= sizeof(stdlib)) return;
#elif defined(BR_LINUX_TEST) && defined(__linux__)
    const char *root = BR_TEST_BUNDLE;
    const char *stdlib = BR_TEST_STDLIB;
#else
#error No supported resource layout
#endif
    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.site_import = 0;
    config.user_site_directory = 0;
    config.install_signal_handlers = 0;
    config.configure_c_stdio = 0;
    config.write_bytecode = 0;
    config.parse_argv = 0;
    config.use_environment = 0;
    config.module_search_paths_set = 1;
    // Exactly two read-only import roots. No CWD, Documents or site-packages.
    if (PyStatus_Exception(PyConfig_SetBytesString(&config, &config.home, root)) ||
        !appendPath(&config, stdlib) || !appendPath(&config, root)) {
        PyConfig_Clear(&config);
        return;
    }
    PyStatus status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) return;
    PyObject *module = PyImport_ImportModule("bloomruntime_catalog");
    if (module) {
        brCatalogFunction = PyObject_GetAttrString(module, "catalog_v1");
        Py_DECREF(module);
    }
    brReady = brCatalogFunction && PyCallable_Check(brCatalogFunction);
    PyErr_Clear();
    PyEval_SaveThread();
}

int BRPythonIncluded(void) { return 1; }

int BRPythonCatalog(uint8_t *output, size_t capacity) {
    if (!output || !capacity || pthread_once(&brOnce, initializeCatalog) || !brReady) return -1;
    PyGILState_STATE state = PyGILState_Ensure();
    PyObject *value = PyObject_CallNoArgs(brCatalogFunction);
    int count = -1;
    if (value && PyUnicode_Check(value)) {
        Py_ssize_t length = 0;
        const char *bytes = PyUnicode_AsUTF8AndSize(value, &length);
        if (bytes && length > 0 && length <= 8192 && (size_t)length <= capacity) {
            memcpy(output, bytes, (size_t)length);
            count = (int)length;
        }
    }
    Py_XDECREF(value);
    PyErr_Clear();
    PyGILState_Release(state);
    return count;
}
#else
#include "BRPython.h"
int BRPythonIncluded(void) { return 0; }
int BRPythonCatalog(uint8_t *output, size_t capacity) {
    (void)output;
    (void)capacity;
    return -1;
}
#endif
