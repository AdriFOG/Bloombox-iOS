// A foreign interpreter is not a provider for this feature.
#include <Python.h>
#include "BRPython.h"
#include <stdio.h>

int main(void) {
    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.write_bytecode = 0;
    config.site_import = 0;
    PyStatus status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) return 1;
    uint8_t output[8192];
    int count = BRPythonCatalog(output, sizeof(output));
    if (count != -1 || !Py_IsInitialized() || PyErr_Occurred()) return 2;
    if (Py_FinalizeEx() < 0) return 3;
    puts("PASS existing interpreter left untouched");
    return 0;
}
