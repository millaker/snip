#import "screen_capture.hh"
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <dispatch/dispatch.h>

CGImageRef CaptureFullScreen() {
  __block CGImageRef capturedImage = nullptr;
  dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);

  auto screenshotHandler = ^(CGImageRef image, NSError *imgError) {
    if (imgError) {
      NSLog(@"[ScreenCaptureKit] captureImageWithFilter error: %@",
            imgError.localizedDescription);
      dispatch_semaphore_signal(semaphore);
      return;
    }
    if (image) {
      capturedImage = CGImageRetain(image);
    }
    dispatch_semaphore_signal(semaphore);
  };

  auto shareableHandler = ^(SCShareableContent *content, NSError *error) {
    if (error) {
      NSLog(@"[ScreenCaptureKit] getShareableContent error: %@",
            error.localizedDescription);
      dispatch_semaphore_signal(semaphore);
      return;
    }
    if (!content.displays.count) {
      NSLog(@"[ScreenCaptureKit] No displays found.");
      dispatch_semaphore_signal(semaphore);
      return;
    }

    NSPoint mouseLoc = [NSEvent mouseLocation];
    NSScreen *targetScreen = nil;
    for (NSScreen *screen in [NSScreen screens]) {
      if (NSPointInRect(mouseLoc, screen.frame)) {
        targetScreen = screen;
        break;
      }
    }
    if (!targetScreen) {
      targetScreen = [NSScreen mainScreen];
    }
    if (!targetScreen) {
      targetScreen = [NSScreen screens].firstObject;
    }

    CGDirectDisplayID targetDisplayID = 0;
    CGFloat scaleFactor = 1.0;
    if (targetScreen) {
      NSNumber *screenNum = targetScreen.deviceDescription[@"NSScreenNumber"];
      if (screenNum) {
        targetDisplayID = (CGDirectDisplayID)[screenNum unsignedIntValue];
      }
      scaleFactor = targetScreen.backingScaleFactor;
    }
    if (scaleFactor <= 0.0) {
      scaleFactor = 2.0;
    }

    SCDisplay *display = nil;
    if (targetDisplayID != 0) {
      for (SCDisplay *d in content.displays) {
        if (d.displayID == targetDisplayID) {
          display = d;
          break;
        }
      }
    }
    if (!display) {
      display = content.displays.firstObject;
    }

    SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display
                                                      excludingWindows:@[]];
    if (@available(macOS 14.2, *)) {
      filter.includeMenuBar = YES;
    }

    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];

    config.width = (size_t)round(display.width * scaleFactor);
    config.height = (size_t)round(display.height * scaleFactor);
    config.captureResolution = SCCaptureResolutionBest;
    config.scalesToFit = NO;
    config.pixelFormat = kCVPixelFormatType_32BGRA;
    config.colorSpaceName = kCGColorSpaceDisplayP3;
    config.showsCursor = NO;

    if (@available(macOS 14.0, *)) {
      [SCScreenshotManager captureImageWithFilter:filter configuration:config
                                completionHandler:screenshotHandler];
    } else {
      NSLog(@"[ScreenCaptureKit] SCScreenshotManager requires macOS 14.0+");
      dispatch_semaphore_signal(semaphore);
    }
  };

  [SCShareableContent
      getShareableContentWithCompletionHandler:shareableHandler];

  dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
  return capturedImage;
}
