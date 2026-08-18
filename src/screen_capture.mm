#import "screen_capture.hh"
#import <CoreGraphics/CoreGraphics.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <dispatch/dispatch.h>

CapturedFrame CaptureFullScreen() {
  __block CapturedFrame frame;
  dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);

  auto screenshotHandler = ^(CGImageRef image, NSError *imgError) {
    if (imgError) {
      NSLog(@"[ScreenCaptureKit] captureImageWithFilter error: %@",
            imgError.localizedDescription);
      dispatch_semaphore_signal(semaphore);
      return;
    }
    if (!image) {
      dispatch_semaphore_signal(semaphore);
      return;
    }

    size_t width = CGImageGetWidth(image);
    size_t height = CGImageGetHeight(image);
    size_t bytesPerRow = width * 4;

    frame.width = width;
    frame.height = height;
    frame.bytesPerRow = bytesPerRow;
    frame.pixels.resize(bytesPerRow * height);

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGBitmapInfo bitmapInfo =
        static_cast<CGBitmapInfo>(kCGImageAlphaPremultipliedLast) |
        static_cast<CGBitmapInfo>(kCGBitmapByteOrder32Big);
    CGContextRef context =
        CGBitmapContextCreate(frame.pixels.data(), width, height, 8,
                              bytesPerRow, colorSpace, bitmapInfo);
    CGColorSpaceRelease(colorSpace);

    if (context) {
      CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
      CGContextRelease(context);
      frame.isValid = true;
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
    config.width = display.width;
    config.height = display.height;
    config.pixelFormat = kCVPixelFormatType_32BGRA;
    config.colorSpaceName = kCGColorSpaceSRGB;
    config.showsCursor = YES;

    if (@available(macOS 14.0, *)) {
      [SCScreenshotManager captureImageWithFilter:filter configuration:config
                                completionHandler:screenshotHandler];
    } else {
      NSLog(@"[ScreenCaptureKit] SCScreenshotManager requires macOS 14.0+");
      dispatch_semaphore_signal(semaphore);
    }
  };

  [SCShareableContent
      getShareableContentExcludingDesktopWindows:YES
                             onScreenWindowsOnly:YES
                               completionHandler:shareableHandler];

  // Wait until capture completes
  dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
  return frame;
}
