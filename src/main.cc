#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <fmt/core.h>

#include "snip_view.hh"

static bool SaveCGImageToPNG(CGImageRef image, const char* filePath) {
  if (!image || !filePath) return false;

  CFStringRef pathStr = CFStringCreateWithCString(kCFAllocatorDefault, filePath,
                                                  kCFStringEncodingUTF8);
  if (!pathStr) return false;

  CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, pathStr,
                                               kCFURLPOSIXPathStyle, false);
  CFRelease(pathStr);
  if (!url) return false;

  CGImageDestinationRef destination =
      CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, nullptr);
  CFRelease(url);
  if (!destination) return false;

  CGImageDestinationAddImage(destination, image, nullptr);
  bool success = CGImageDestinationFinalize(destination);
  CFRelease(destination);
  return success;
}

int main() {
  const char* outputPath = "screenshot.png";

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

  bool success = SaveCGImageToPNG(cropped, outputPath);
  CGImageRelease(cropped);

  if (!success) {
    fmt::print(stderr, "Failed to write PNG image to {}\n", outputPath);
    return 1;
  }

  fmt::print("Successfully saved cropped screenshot to {}\n", outputPath);
  return 0;
}
