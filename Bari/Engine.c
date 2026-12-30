#define PY_SSIZE_T_CLEAN
#include <Python/Python.h>
#include "Engine.h"
#include <ifaddrs.h>
#include <net/if.h>
#include <arpa/inet.h>
#include <stdatomic.h>
#include <limits.h>
#include <string.h>

#if PY_MAJOR_VERSION != 3 || PY_MINOR_VERSION != 13
#error Requires CPython 3.13
#endif

static atomic_bool visible;
void BariActive(bool active) { atomic_store(&visible, active); }

static PyObject *foreground(PyObject *self, PyObject *args) {
    return PyBool_FromLong(atomic_load(&visible));
}

static void formatIP(const struct sockaddr *a, char *buf) {
    if (!a) return;
    if (a->sa_family == AF_INET)
        inet_ntop(AF_INET, &((const struct sockaddr_in *)a)->sin_addr, buf, INET6_ADDRSTRLEN);
    if (a->sa_family == AF_INET6)
        inet_ntop(AF_INET6, &((const struct sockaddr_in6 *)a)->sin6_addr, buf, INET6_ADDRSTRLEN);
}

static PyObject *interfaces(PyObject *self, PyObject *args) {
    struct ifaddrs *list;
    if (getifaddrs(&list)) return PyErr_SetFromErrno(PyExc_OSError);
    PyObject *rows = PyList_New(0);
    for (struct ifaddrs *p = list; rows && p; p = p->ifa_next) {
        if (!p->ifa_addr || !(p->ifa_flags & IFF_UP)) continue;
        int family = p->ifa_addr->sa_family;
        if (family != AF_INET && family != AF_INET6) continue;
        char addr[INET6_ADDRSTRLEN] = "", mask[INET6_ADDRSTRLEN] = "", peer[INET6_ADDRSTRLEN] = "";
        formatIP(p->ifa_addr, addr);
        formatIP(p->ifa_netmask, mask);
        if (p->ifa_flags & IFF_POINTOPOINT) formatIP(p->ifa_dstaddr, peer);
        PyObject *row = Py_BuildValue("(sisss)", p->ifa_name, family == AF_INET6, addr, mask, peer);
        if (!row || PyList_Append(rows, row)) Py_CLEAR(rows);
        Py_XDECREF(row);
    }
    freeifaddrs(list);
    return rows;
}

static PyMethodDef api[] = {
    {"interfaces", interfaces, METH_NOARGS, NULL},
    {"foreground", foreground, METH_NOARGS, NULL},
    {NULL, NULL, 0, NULL}
};
static struct PyModuleDef module = { PyModuleDef_HEAD_INIT, "_bloom_ios", NULL, -1, api };
static PyObject *newModule(void) { return PyModule_Create(&module); }
static PyObject *handler;

#ifdef BARI_TEST
// On iOS PyErr_Print can write to the device log instead of the test's stderr.
static void probeError(const char *stage) {
    PyObject *exc = PyErr_GetRaisedException();
    PyObject *description = exc ? PyObject_Str(exc) : NULL;
    fprintf(stderr, "%s: %s: %s\n", stage, exc ? Py_TYPE(exc)->tp_name : "unknown",
            description ? PyUnicode_AsUTF8(description) : "no Python exception");
    Py_XDECREF(description);
    Py_XDECREF(exc);
}
#endif

static int start(const char *executable, const char *root) {
    if (Py_IsInitialized() || PyImport_AppendInittab("_bloom_ios", newModule) < 0) return 0;
    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.install_signal_handlers = config.site_import = config.write_bytecode = 0;
    config.configure_c_stdio = config.parse_argv = config.use_environment = 0;
    config.module_search_paths_set = 1;
    int ok = !PyStatus_Exception(PyConfig_SetBytesString(&config, &config.home, root))
          && !PyStatus_Exception(PyConfig_SetBytesString(&config, &config.executable, executable));
    const char *paths[] = {"lib/python3.13", "lib/python3.13/lib-dynload", "packages", ""};
    for (int i = 0; i < 4 && ok; ++i) {
        char path[PATH_MAX];
        int n = snprintf(path, sizeof(path), "%s/%s", root, paths[i]);
        wchar_t *wide = n > 0 && n < sizeof(path) ? Py_DecodeLocale(path, NULL) : NULL;
        ok = wide && !PyStatus_Exception(PyWideStringList_Append(&config.module_search_paths, wide));
        PyMem_RawFree(wide);
    }
    if (ok) {
        PyStatus status = Py_InitializeFromConfig(&config);
        ok = !PyStatus_Exception(status);
#ifdef BARI_TEST
        if (!ok) fprintf(stderr, "Interpreter startup: %s\n", status.err_msg ? status.err_msg : "unknown");
#endif
    }
    PyConfig_Clear(&config);
    if (!ok) return 0;
    PyObject *adapter = PyImport_ImportModule("bloom_bari");
    if (adapter) handler = PyObject_GetAttrString(adapter, "dispatch");
    Py_XDECREF(adapter);
#ifdef BARI_TEST
    if (!handler) probeError("Adapter import");
#endif
    PyErr_Clear();
    PyEval_SaveThread();
    return handler != NULL;
}

// Called only on the extension's serial queue. No interpreter in the launcher.
char *BariCall(const char *executable, const char *root, const char *request) {
    if (!handler && !start(executable, root)) return NULL;
    PyGILState_STATE guard = PyGILState_Ensure();
    PyObject *reply = PyObject_CallFunction(handler, "s", request);
    const char *s = reply ? PyUnicode_AsUTF8(reply) : NULL;
#ifdef BARI_TEST
    if (!s) probeError("Probe call");
#endif
    char *result = s ? strdup(s) : NULL;
    Py_XDECREF(reply);
    PyErr_Clear();
    PyGILState_Release(guard);
    return result;
}
