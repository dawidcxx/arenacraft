#pragma once

#include <stddef.h>
#include <stdint.h>

// Each name is borrowed for one callback. Returning false stops enumeration.
using VisitName = bool (*)(void*, const char*);

extern "C" uint32_t list_mpq(const char* path, VisitName visit, void* ctx);
extern "C" uint32_t list_casc(const char* path, const char* listfile, VisitName visit, void* ctx);
extern "C" uint32_t extract_mpq(const char* path, const char* name, const char* output);
extern "C" uint32_t extract_casc(const char* path, const char* name, const char* output);
extern "C" uint32_t create_mpq(const char* path, const char* const* sources, const char* const* names, size_t count);
