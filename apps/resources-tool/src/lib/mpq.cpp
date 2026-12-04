#include "native.h"
#include <StormLib.h>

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
