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

    SCDisplay *display = content.displays.firstObject;
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display
                                                      excludingWindows:@[]];

    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];

    CGFloat scaleFactor = 1.0;
    for (NSScreen *screen in [NSScreen screens]) {
      NSNumber *screenNum = screen.deviceDescription[@"NSScreenNumber"];
      if (screenNum && screenNum.unsignedIntValue == display.displayID) {
        scaleFactor = screen.backingScaleFactor;
        break;
      }
    }
    if (scaleFactor <= 1.0 && [NSScreen mainScreen]) {
      scaleFactor = [NSScreen mainScreen].backingScaleFactor;
    }
    if (scaleFactor <= 0.0) {
      scaleFactor = 2.0;
    }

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
