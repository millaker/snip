#pragma once
#include <CoreGraphics/CoreGraphics.h>

/// Opens an annotation window for the given image.
/// Blocks until the user saves, copies, or closes the window.
void AnnotateImage(CGImageRef image);
