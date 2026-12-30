#pragma once
#include <stdbool.h>
char *BariCall(const char *executable, const char *root, const char *request);
void BariActive(bool active);
