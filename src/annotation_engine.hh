#pragma once
#include <CoreGraphics/CoreGraphics.h>

/// Opens an annotation window for the given image and returns immediately.
void AnnotateImage(CGImageRef image, void (^completion)(void));
