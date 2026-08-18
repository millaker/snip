#include <fmt/core.h>

#include "screen_capture.hh"

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

int main() {
  const char *outputPath = "screenshot.png";

  fmt::print("Capturing full screen...\n");
  CapturedFrame frame = CaptureFullScreen();

  if (!frame.isValid || frame.pixels.empty()) {
    fmt::print(stderr, "Failed to capture screen frame.\n");
    return 1;
  }

  fmt::print("Captured frame: {}x{}, bytesPerRow: {}, size: {} bytes\n",
             frame.width, frame.height, frame.bytesPerRow, frame.pixels.size());

  int success = stbi_write_png(
      outputPath, static_cast<int>(frame.width), static_cast<int>(frame.height),
      4, frame.pixels.data(), static_cast<int>(frame.bytesPerRow));

  if (!success) {
    fmt::print(stderr, "Failed to write PNG image to {}\n", outputPath);
    return 1;
  }

  fmt::print("Successfully saved screenshot to {}\n", outputPath);
  return 0;
}
