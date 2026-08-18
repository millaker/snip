#pragma once
#include <cstddef>
#include <cstdint>
#include <vector>

struct CapturedFrame {
  std::vector<uint8_t> pixels;
  size_t width = 0;
  size_t height = 0;
  size_t bytesPerRow = 0;
  bool isValid = false;
};

CapturedFrame CaptureFullScreen();
