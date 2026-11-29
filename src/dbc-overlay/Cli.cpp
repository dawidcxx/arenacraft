/*
 * `ac dbc-overlay` command line front end.
 *
 * Parsing stays on the C++ side (like the other `ac` sub programs) and the
 * target directory is handed to the Zig implementation through the C ABI in
 * DbcOverlay.h / main.zig.
 */

#include "DbcOverlay.h"

#include <argparse/argparse.hpp>
#include <iostream>
#include <string>

int dbc_overlay_main(int argc, char** argv)
{
  argparse::ArgumentParser parser("ac dbc-overlay", "1.0");
  parser.add_description("Upsert the DBC overrides in src/dbc-overlay/zon/*.zon into <target_directory>");
  parser.add_argument("target_directory").help("directory containing the .dbc files to patch");

  try
  {
    parser.parse_args(argc, argv);
  }
  catch (std::exception const& err)
  {
    std::cerr << err.what() << std::endl;
    std::cerr << parser << std::endl;
    return 1;
  }

  std::string const targetDirectory = parser.get<std::string>("target_directory");
  return dbcOverlayRun(targetDirectory.c_str());
}
