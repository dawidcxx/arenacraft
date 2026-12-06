#include "native.h"
#include <StormLib.h>
#include <cstdio>
#include <string>

// StormLib's portable headers do not expose these Win32 codes on every host.
static constexpr uint32_t write_fault = 29;

static std::string mpq_name(const char* name)
{
  std::string normalized(name);
  for (char& c : normalized)
    if (c == '/')
      c = '\\';
  return normalized;
}

static uint32_t copy_mpq_file(HANDLE file, const char* output)
{
  std::FILE* out = std::fopen(output, "wb");
  if (!out)
    return ERROR_ACCESS_DENIED;

  uint32_t result = 0;
  char     buffer[64 * 1024];
  for (;;)
  {
    DWORD read = 0;
    if (!SFileReadFile(file, buffer, sizeof(buffer), &read, nullptr))
    {
      DWORD error = SErrGetLastError();
      if (error != ERROR_HANDLE_EOF)
      {
        result = error;
        break;
      }
    }
    if (!read)
      break;
    if (std::fwrite(buffer, 1, read, out) != read)
    {
      result = write_fault;
      break;
    }
  }

  if (std::fclose(out) != 0 && !result)
    result = write_fault;
  return result;
}

uint32_t list_mpq(const char* path, VisitName visit, void* ctx)
{
  HANDLE archive;
  if (!SFileOpenArchive(path, 0, MPQ_OPEN_READ_ONLY, &archive))
    return SErrGetLastError();

  SFILE_FIND_DATA entry;
  HANDLE          search = SFileFindFirstFile(archive, "*", &entry, nullptr);
  uint32_t        error  = 0;
  if (search)
  {
    while (visit(ctx, entry.cFileName))
    {
      if (!SFileFindNextFile(search, &entry))
      {
        error = SErrGetLastError();
        break;
      }
    }
    SFileFindClose(search);
  }
  else
    error = SErrGetLastError();
  SFileCloseArchive(archive);
  return error == ERROR_NO_MORE_FILES ? 0 : error;
}

uint32_t extract_mpq(const char* path, const char* name, const char* output)
{
  HANDLE archive;
  if (!SFileOpenArchive(path, 0, MPQ_OPEN_READ_ONLY, &archive))
    return SErrGetLastError();

  const std::string entry = mpq_name(name);
  HANDLE            file;
  if (!SFileOpenFileEx(archive, entry.c_str(), SFILE_OPEN_FROM_MPQ, &file))
  {
    uint32_t error = SErrGetLastError();
    SFileCloseArchive(archive);
    return error;
  }

  uint32_t result = copy_mpq_file(file, output);
  SFileCloseFile(file);
  SFileCloseArchive(archive);
  return result;
}

uint32_t create_mpq(const char* path, const char* const* sources, const char* const* names, size_t count)
{
  if (count >= HASH_TABLE_SIZE_MAX)
    return ERROR_INVALID_PARAMETER;
  for (size_t i = 0; i < count; ++i)
    if (strlen(names[i]) >= MAX_PATH)
      return ERROR_INVALID_PARAMETER;

  HANDLE archive;
  if (!SFileCreateArchive(path, MPQ_CREATE_ARCHIVE_V2 | MPQ_CREATE_LISTFILE, count ? static_cast<DWORD>(count) : 1,
                          &archive))
    return SErrGetLastError();

  for (size_t i = 0; i < count; ++i)
  {
    if (!SFileAddFileEx(archive, sources[i], names[i], MPQ_FILE_COMPRESS, MPQ_COMPRESSION_ZLIB, MPQ_COMPRESSION_ZLIB))
    {
      uint32_t error = SErrGetLastError();
      SFileCloseArchive(archive);
      return error;
    }
  }
  return SFileCloseArchive(archive) ? 0 : SErrGetLastError();
}
