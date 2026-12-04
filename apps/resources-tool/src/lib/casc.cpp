#include "native.h"
#include <CascLib.h>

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
