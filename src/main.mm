#include <fmt/core.h>

#include <argparse/argparse.hpp>
#include <iostream>
#include <string>

#include "daemon.hh"
#include "pipeline.hh"
#include "preferences.hh"

#ifndef SNIP_VERSION
#define SNIP_VERSION "1.0.0"
#endif

int main(int argc, char* argv[]) {
  argparse::ArgumentParser program("snip", SNIP_VERSION);

  program.add_description(
      "A fast, lightweight macOS screenshot and annotation tool.\n"
      "By default, snip runs in the background as a menu bar daemon.\n"
      "Use -c / --capture to directly run the capture pipeline.");

  program.add_argument("-c", "--capture")
      .help("Run the screen capture and annotation pipeline directly")
      .default_value(false)
      .implicit_value(true);

  program.add_argument("-d", "--dir")
      .help("Directory to save screenshots (overrides default preference)")
      .default_value(std::string{""});

  try {
    program.parse_args(argc, argv);
  } catch (const std::exception& err) {
    std::cerr << "Error: " << err.what() << "\n\n";
    std::cerr << program;
    return 1;
  }

  std::string dirArg = program.get<std::string>("--dir");
  if (!dirArg.empty()) {
    SetSaveDirectoryOverride(dirArg);
  }

  if (program.get<bool>("--capture")) {
    return RunCapturePipeline();
  } else {
    return RunDaemon();
  }
}
