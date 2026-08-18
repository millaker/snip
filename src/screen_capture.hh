#pragma once
#include <CoreGraphics/CoreGraphics.h>

/// Captures the primary display (caller releases via CGImageRelease).
CGImageRef CaptureFullScreen();
