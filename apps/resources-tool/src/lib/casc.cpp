#include "native.h"
#include <CascLib.h>
#include <algorithm>
#include <cstdio>
#include <string>

// CascLib's portable headers do not expose these Win32 codes on every host.
static constexpr uint32_t read_fault  = 30;
static constexpr uint32_t write_fault = 29;

static std::string casc_name(const char* name)
{
  std::string normalized(name);
  for (char& c : normalized)
    if (c == '/')
      c = '\\';
  return normalized;
}

uint32_t list_casc(const char* path, const char* listfile, VisitName visit, void* ctx)
{
  HANDLE                 storage;
  CASC_OPEN_STORAGE_ARGS args{};
  args.Size         = sizeof(args);
  args.szLocalPath  = path;
  args.dwLocaleMask = CASC_LOCALE_ALL;
  if (!CascOpenStorageEx(nullptr, &args, false, &storage))
    return GetCascError();

  CASC_FIND_DATA entry;
  HANDLE         search = CascFindFirstFile(storage, "*", &entry, listfile);
  // CascLib 3.0 returns the sentinel without setting last error on an empty search.
  if (search != INVALID_HANDLE_VALUE && search != nullptr)
  {
    do
    {
      if (!visit(ctx, entry.szFileName))
        break;
    } while (CascFindNextFile(search, &entry));
    CascFindClose(search);
  }
  CascCloseStorage(storage);
  return 0;
}

uint32_t extract_casc(const char* path, const char* name, const char* output)
{
  HANDLE                 storage;
  CASC_OPEN_STORAGE_ARGS args{};
  args.Size         = sizeof(args);
  args.szLocalPath  = path;
  args.dwLocaleMask = CASC_LOCALE_ALL;
  if (!CascOpenStorageEx(nullptr, &args, false, &storage))
    return GetCascError();

  const std::string entry = casc_name(name);
  HANDLE            file;
  if (!CascOpenFile(storage, entry.c_str(), 0, CASC_OPEN_BY_NAME, &file))
  {
    uint32_t error = GetCascError();
    CascCloseStorage(storage);
    return error;
  }

  ULONGLONG size = 0;
  if (!CascGetFileSize64(file, &size))
  {
    uint32_t error = GetCascError();
    CascCloseFile(file);
    CascCloseStorage(storage);
    return error;
  }

  std::FILE* out = std::fopen(output, "wb");
  if (!out)
  {
    CascCloseFile(file);
    CascCloseStorage(storage);
    return ERROR_ACCESS_DENIED;
  }

  uint32_t result = 0;
  char     buffer[64 * 1024];
  for (ULONGLONG offset = 0; offset < size;)
  {
    DWORD to_read = static_cast<DWORD>(std::min<ULONGLONG>(sizeof(buffer), size - offset));
    DWORD read    = 0;
    if (!CascReadFile(file, buffer, to_read, &read) || !read)
    {
      result = GetCascError();
      if (!result)
        result = read_fault;
      break;
    }
    if (std::fwrite(buffer, 1, read, out) != read)
    {
      result = write_fault;
      break;
    }
    offset += read;
  }

  if (std::fclose(out) != 0 && !result)
    result = write_fault;
  CascCloseFile(file);
  CascCloseStorage(storage);
  return result;
}
