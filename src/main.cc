#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <fmt/core.h>

#include "annotation_engine.hh"
#include "snip_view.hh"

int main() {
  fmt::print(
      "Starting snip session... Drag a rectangle with mouse (ESC to "
      "cancel).\n");
  CGImageRef cropped = SnipScreen();

  if (!cropped) {
    fmt::print("Snip cancelled or failed.\n");
    return 1;
  }

  size_t width = CGImageGetWidth(cropped);
  size_t height = CGImageGetHeight(cropped);
  fmt::print("Cropped image: {}x{}\n", width, height);

  fmt::print("Opening annotation engine...\n");
  AnnotateImage(cropped);
  CGImageRelease(cropped);

  return 0;
}
