/*
 * C ABI of the Zig `ac dbc-overlay` implementation (see main.zig).
 */

#pragma once

#ifdef __cplusplus
extern "C"
{
#endif

  /// Applies every compiled-in DBC overlay to `target_directory`.
  /// Returns 0 on success, 1 on an I/O/format error and 2 for a bad argument.
  int dbcOverlayRun(char const* target_directory);

#ifdef __cplusplus
}
#endif
