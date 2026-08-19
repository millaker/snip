#include "pipeline.hh"

#import <Cocoa/Cocoa.h>

#include <CoreGraphics/CoreGraphics.h>
#include <fmt/core.h>

#include "annotation_engine.hh"
#include "snip_view.hh"

int RunCapturePipeline() {
  @autoreleasepool {
    [NSApplication sharedApplication];

    fmt::print("Starting snip session... Drag a rectangle with mouse (ESC to "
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
    AnnotateImage(cropped, ^{
      CGImageRelease(cropped);
      [NSApp stop:nil];
      NSEvent *nudge = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                          location:NSZeroPoint
                                     modifierFlags:0
                                         timestamp:0
                                      windowNumber:0
                                           context:nil
                                           subtype:0
                                             data1:0
                                             data2:0];
      [NSApp postEvent:nudge atStart:YES];
    });

    // The annotation window is driven from here.
    [NSApp run];
  }

  return 0;
}
