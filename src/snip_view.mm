#import "snip_view.hh"
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import "screen_capture.hh"

@class SnipView;

@interface SnipWindow : NSWindow
@end

@interface SnipView : NSView {
  CGImageRef _backgroundImage;
  BOOL _isDragging;
  NSPoint _startPoint;
  NSPoint _currentPoint;
  NSRect _selectionRect;
  CGImageRef _croppedResult;
}

@property(nonatomic, readonly) CGImageRef croppedResult;

- (instancetype)initWithFrame:(NSRect)frameRect
              backgroundImage:(CGImageRef)bgImage;
- (void)cancelSnip;
@end

@implementation SnipWindow
- (BOOL)canBecomeKeyWindow {
  return YES;
}
- (BOOL)canBecomeMainWindow {
  return YES;
}
- (void)setLevel:(NSWindowLevel)level {
  (void)level;
  [super setLevel:NSScreenSaverWindowLevel];
}
- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen {
  return screen ? screen.frame : frameRect;
}
@end

@implementation SnipView

@synthesize croppedResult = _croppedResult;

- (instancetype)initWithFrame:(NSRect)frameRect
              backgroundImage:(CGImageRef)bgImage {
  self = [super initWithFrame:frameRect];
  if (self) {
    NSAssert(bgImage != nullptr,
             @"SnipView must be initialized with a valid background image");
    self.wantsLayer = YES;
    _backgroundImage = CGImageRetain(bgImage);
    _isDragging = NO;
    _startPoint = NSZeroPoint;
    _currentPoint = NSZeroPoint;
    _selectionRect = NSZeroRect;
    _croppedResult = nullptr;
  }
  return self;
}

- (void)dealloc {
  CGImageRelease(_backgroundImage);
  _backgroundImage = nullptr;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  (void)event;
  return YES;
}

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (void)resetCursorRects {
  [super resetCursorRects];
  [self addCursorRect:self.bounds cursor:[NSCursor crosshairCursor]];
}

- (void)mouseDown:(NSEvent *)event {
  _startPoint = [self convertPoint:event.locationInWindow fromView:nil];
  _currentPoint = _startPoint;
  _selectionRect = NSMakeRect(_startPoint.x, _startPoint.y, 0, 0);
  _isDragging = YES;
  [self setNeedsDisplay:YES];
}

- (void)mouseDragged:(NSEvent *)event {
  if (!_isDragging) return;
  _currentPoint = [self convertPoint:event.locationInWindow fromView:nil];
  CGFloat x = fmin(_startPoint.x, _currentPoint.x);
  CGFloat y = fmin(_startPoint.y, _currentPoint.y);
  CGFloat w = fabs(_currentPoint.x - _startPoint.x);
  CGFloat h = fabs(_currentPoint.y - _startPoint.y);
  _selectionRect = NSIntersectionRect(NSMakeRect(x, y, w, h), self.bounds);
  [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
  if (!_isDragging) return;
  _currentPoint = [self convertPoint:event.locationInWindow fromView:nil];
  CGFloat x = fmin(_startPoint.x, _currentPoint.x);
  CGFloat y = fmin(_startPoint.y, _currentPoint.y);
  CGFloat w = fabs(_currentPoint.x - _startPoint.x);
  CGFloat h = fabs(_currentPoint.y - _startPoint.y);
  _selectionRect = NSIntersectionRect(NSMakeRect(x, y, w, h), self.bounds);
  _isDragging = NO;

  if (_selectionRect.size.width > 2.0 && _selectionRect.size.height > 2.0) {
    size_t imgWidth = CGImageGetWidth(_backgroundImage);
    size_t imgHeight = CGImageGetHeight(_backgroundImage);
    CGFloat viewWidth = self.bounds.size.width;
    CGFloat viewHeight = self.bounds.size.height;

    CGFloat scaleX = (CGFloat)imgWidth / viewWidth;
    CGFloat scaleY = (CGFloat)imgHeight / viewHeight;

    CGFloat cropX = _selectionRect.origin.x * scaleX;
    CGFloat cropWidth = _selectionRect.size.width * scaleX;
    CGFloat cropHeight = _selectionRect.size.height * scaleY;
    CGFloat cropY =
        (viewHeight - (_selectionRect.origin.y + _selectionRect.size.height)) *
        scaleY;

    cropX = fmax(0.0, fmin(cropX, (CGFloat)imgWidth));
    cropY = fmax(0.0, fmin(cropY, (CGFloat)imgHeight));
    cropWidth = fmin(cropWidth, (CGFloat)imgWidth - cropX);
    cropHeight = fmin(cropHeight, (CGFloat)imgHeight - cropY);

    if (cropWidth > 0 && cropHeight > 0) {
      CGRect cropPixelRect = CGRectMake(cropX, cropY, cropWidth, cropHeight);
      _croppedResult =
          CGImageCreateWithImageInRect(_backgroundImage, cropPixelRect);
    }

    if (_croppedResult) {
      [NSApp stopModalWithCode:NSModalResponseOK];
      return;
    }
  }

  // If the user just clicked without dragging (or dragged <= 2px),
  // do not finish or cancel the session. Reset the selection and let the user
  // try again.
  _selectionRect = NSZeroRect;
  [self setNeedsDisplay:YES];
}

- (void)cancelSnip {
  _isDragging = NO;
  if (_croppedResult) {
    CGImageRelease(_croppedResult);
    _croppedResult = nullptr;
  }
  [NSApp stopModalWithCode:NSModalResponseCancel];
}

- (void)keyDown:(NSEvent *)event {
  if (event.keyCode == 53) {  // ESC
    [self cancelSnip];
  } else {
    [super keyDown:event];
  }
}

- (BOOL)performKeyEquivalent:(NSEvent *)event {
  if (event.keyCode == 53) {  // ESC
    [self cancelSnip];
    return YES;
  }
  return [super performKeyEquivalent:event];
}

- (void)cancelOperation:(id)sender {
  (void)sender;
  [self cancelSnip];
}

- (void)drawRect:(NSRect)dirtyRect {
  [super drawRect:dirtyRect];
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);

  CGContextDrawImage(ctx, NSRectToCGRect(self.bounds), _backgroundImage);

  if (_isDragging && _selectionRect.size.width > 0 &&
      _selectionRect.size.height > 0) {
    NSBezierPath *maskPath = [NSBezierPath bezierPathWithRect:self.bounds];
    [maskPath
        appendBezierPath:[NSBezierPath bezierPathWithRect:_selectionRect]];
    [maskPath setWindingRule:NSWindingRuleEvenOdd];
    [[NSColor colorWithCalibratedWhite:0.0 alpha:0.45] setFill];
    [maskPath fill];

    [[NSColor whiteColor] setStroke];
    NSBezierPath *borderPath = [NSBezierPath
        bezierPathWithRect:NSInsetRect(_selectionRect, -0.5, -0.5)];
    [borderPath setLineWidth:1.5];
    [borderPath stroke];

    CGFloat scaleX =
        (CGFloat)CGImageGetWidth(_backgroundImage) / self.bounds.size.width;
    CGFloat scaleY =
        (CGFloat)CGImageGetHeight(_backgroundImage) / self.bounds.size.height;
    int pxW = (int)round(_selectionRect.size.width * scaleX);
    int pxH = (int)round(_selectionRect.size.height * scaleY);

    NSString *dimText = [NSString stringWithFormat:@"%d × %d px", pxW, pxH];
    NSDictionary *textAttrs = @{
      NSFontAttributeName : [NSFont systemFontOfSize:11.0
                                              weight:NSFontWeightMedium],
      NSForegroundColorAttributeName : [NSColor whiteColor]
    };
    NSSize textSize = [dimText sizeWithAttributes:textAttrs];
    CGFloat badgePadX = 8.0;
    CGFloat badgePadY = 4.0;
    CGFloat badgeW = textSize.width + badgePadX * 2;
    CGFloat badgeH = textSize.height + badgePadY * 2;

    CGFloat badgeX =
        _selectionRect.origin.x + (_selectionRect.size.width - badgeW) / 2.0;
    badgeX = fmax(10.0, fmin(badgeX, self.bounds.size.width - badgeW - 10.0));

    CGFloat badgeY = _selectionRect.origin.y - badgeH - 8.0;
    if (badgeY < 10.0) {
      badgeY = _selectionRect.origin.y + _selectionRect.size.height + 8.0;
    }
    if (badgeY + badgeH > self.bounds.size.height - 10.0) {
      badgeY = _selectionRect.origin.y + 10.0;
    }

    NSRect badgeRect = NSMakeRect(badgeX, badgeY, badgeW, badgeH);
    NSBezierPath *badgeBg = [NSBezierPath bezierPathWithRoundedRect:badgeRect
                                                            xRadius:4.0
                                                            yRadius:4.0];
    [[NSColor colorWithCalibratedWhite:0.1 alpha:0.85] setFill];
    [badgeBg fill];

    NSRect textRect = NSMakeRect(badgeX + badgePadX, badgeY + badgePadY,
                                 textSize.width, textSize.height);
    [dimText drawInRect:textRect withAttributes:textAttrs];
  } else {
    [[NSColor colorWithCalibratedWhite:0.0 alpha:0.3] setFill];
    NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);
  }
}
@end

CGImageRef SnipArea(CGImageRef backgroundImage) {
  if (!backgroundImage) {
    return nullptr;
  }

  @autoreleasepool {
    [NSApplication sharedApplication];

    NSPoint mouseLoc = [NSEvent mouseLocation];
    NSScreen *screen = nil;
    for (NSScreen *s in [NSScreen screens]) {
      if (NSPointInRect(mouseLoc, s.frame)) {
        screen = s;
        break;
      }
    }
    if (!screen) {
      screen = [NSScreen mainScreen] ?: [NSScreen screens].firstObject;
    }
    if (!screen) {
      return nullptr;
    }
    NSRect screenRect = screen.frame;

    SnipWindow *window =
        [[SnipWindow alloc] initWithContentRect:screenRect
                                      styleMask:NSWindowStyleMaskBorderless
                                        backing:NSBackingStoreBuffered
                                          defer:NO
                                         screen:screen];
    [window setReleasedWhenClosed:NO];
    [window setFrame:screenRect display:YES];
    [window setLevel:NSScreenSaverWindowLevel];
    [window setOpaque:NO];
    [window setBackgroundColor:[NSColor clearColor]];
    [window setHasShadow:NO];
    [window setMovable:NO];
    [window setMovableByWindowBackground:NO];
    [window setMinSize:screenRect.size];
    [window setMaxSize:screenRect.size];
    [window setIgnoresMouseEvents:NO];
    [window setAcceptsMouseMovedEvents:YES];
    [window
        setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces |
                              NSWindowCollectionBehaviorFullScreenAuxiliary];

    SnipView *view =
        [[SnipView alloc] initWithFrame:NSMakeRect(0, 0, screenRect.size.width,
                                                   screenRect.size.height)
                        backgroundImage:backgroundImage];
    [window setContentView:view];

    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:view];
    [window invalidateCursorRectsForView:view];
    [[NSCursor crosshairCursor] push];

    NSModalResponse response = [NSApp runModalForWindow:window];

    [NSCursor pop];

    CGImageRef result =
        (response == NSModalResponseOK) ? view.croppedResult : nullptr;
    if (!result && view.croppedResult) {
      CGImageRelease(view.croppedResult);
    }

    [window orderOut:nil];
    [window close];

    return result;
  }
}

CGImageRef SnipScreen() {
  CGImageRef fullScreen = CaptureFullScreen();
  if (!fullScreen) {
    return nullptr;
  }
  CGImageRef cropped = SnipArea(fullScreen);
  CGImageRelease(fullScreen);
  return cropped;
}
