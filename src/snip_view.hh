#pragma once
#include <CoreGraphics/CoreGraphics.h>

/// Interactively crops primary display (returns retained CGImageRef or nullptr
/// if cancelled).
CGImageRef SnipScreen();

/// Interactively crops a provided image (returns retained CGImageRef or nullptr
/// if cancelled).
CGImageRef SnipArea(CGImageRef backgroundImage);
