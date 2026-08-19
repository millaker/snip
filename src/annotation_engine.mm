#import "annotation_engine.hh"
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <fmt/chrono.h>
#include <fmt/core.h>
#include <chrono>
#include <cmath>
#include <ctime>
#include <memory>
#include <string>
#include <vector>
#import "preferences.hh"

static std::string GenerateScreenshotFilename() {
  auto now = std::chrono::system_clock::now();
  return fmt::format("screenshot_{:%Y%m%d_%H%M%S}.png",
                     fmt::localtime(std::chrono::system_clock::to_time_t(now)));
}

enum class AnnotationTool { Pan, FreeDraw, Rectangle, Arrow, Text };

struct Annotation {
  virtual ~Annotation() = default;
  virtual void draw() const = 0;
};

struct PathAnnotation : Annotation {
  NSBezierPath *path;
  PathAnnotation() {
    path = [NSBezierPath bezierPath];
    [path setLineWidth:4.0];
    [path setLineCapStyle:NSLineCapStyleRound];
    [path setLineJoinStyle:NSLineJoinStyleRound];
  }
  void draw() const override {
    [[NSColor redColor] setStroke];
    [path stroke];
  }
};

struct RectAnnotation : Annotation {
  NSPoint startPoint;
  NSRect rect;
  void draw() const override {
    [[NSColor redColor] setStroke];
    NSBezierPath *path = [NSBezierPath bezierPathWithRect:rect];
    [path setLineWidth:4.0];
    [path setLineJoinStyle:NSLineJoinStyleMiter];
    [path stroke];
  }
};

struct ArrowAnnotation : Annotation {
  NSPoint start;
  NSPoint end;
  void draw() const override {
    CGFloat dx = end.x - start.x;
    CGFloat dy = end.y - start.y;
    CGFloat length = std::hypot(dx, dy);
    if (length < 1.0) return;

    CGFloat ux = dx / length;
    CGFloat uy = dy / length;
    CGFloat nx = -uy;
    CGFloat ny = ux;

    CGFloat headLength = 16.0;
    CGFloat headWidth = 9.0;

    // Terminate shaft before arrowhead tip so round cap doesn't protrude past
    // tip
    CGFloat shaftEndLength = fmax(0.0, length - headLength * 0.7);
    NSPoint shaftEnd = NSMakePoint(start.x + shaftEndLength * ux,
                                   start.y + shaftEndLength * uy);

    [[NSColor redColor] setStroke];
    [[NSColor redColor] setFill];

    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setLineWidth:4.0];
    [path setLineCapStyle:NSLineCapStyleRound];
    [path moveToPoint:start];
    [path lineToPoint:shaftEnd];
    [path stroke];

    // Sharp filled arrowhead at endpoint
    NSPoint p0 = end;
    NSPoint p1 = NSMakePoint(end.x - headLength * ux + headWidth * nx,
                             end.y - headLength * uy + headWidth * ny);
    NSPoint p2 = NSMakePoint(end.x - headLength * ux - headWidth * nx,
                             end.y - headLength * uy - headWidth * ny);

    NSBezierPath *head = [NSBezierPath bezierPath];
    [head moveToPoint:p0];
    [head lineToPoint:p1];
    [head lineToPoint:p2];
    [head closePath];
    [head fill];
  }
};

struct TextAnnotation : Annotation {
  NSRect rect;
  NSString *text;
  NSFont *font;
  NSColor *color;

  TextAnnotation(NSRect r, NSString *t)
      : rect(r),
        text([t copy]),
        font([NSFont boldSystemFontOfSize:22.0]),
        color([NSColor redColor]) {}

  void draw() const override {
    if (!text || text.length == 0) return;
    NSDictionary *attrs = @{
      NSFontAttributeName : font ? font : [NSFont boldSystemFontOfSize:22.0],
      NSForegroundColorAttributeName : color ? color : [NSColor redColor]
    };
    [text drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin |
                                    NSStringDrawingUsesFontLeading
            attributes:attrs];
  }
};

@protocol InlineTextViewDelegate <NSObject>
- (void)inlineTextViewDidCommit:(NSTextView *)textView;
- (void)inlineTextViewDidCancel:(NSTextView *)textView;
@end

@interface InlineAnnotationTextView : NSTextView
@property(nonatomic, weak) id<InlineTextViewDelegate> inlineDelegate;
@end

@implementation InlineAnnotationTextView
- (void)keyDown:(NSEvent *)event {
  if (event.keyCode == 53) {  // ESC
    if ([self.inlineDelegate
            respondsToSelector:@selector(inlineTextViewDidCancel:)]) {
      [self.inlineDelegate inlineTextViewDidCancel:self];
      return;
    }
  }

  NSUInteger flags =
      event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
  if ((flags & NSEventModifierFlagCommand) &&
      (event.keyCode == 36 || event.keyCode == 76)) {  // Cmd + Return / Enter
    if ([self.inlineDelegate
            respondsToSelector:@selector(inlineTextViewDidCommit:)]) {
      [self.inlineDelegate inlineTextViewDidCommit:self];
      return;
    }
  }

  [super keyDown:event];
}
@end

@interface CenteringClipView : NSClipView
@end

@implementation CenteringClipView
- (NSRect)constrainBoundsRect:(NSRect)proposedBounds {
  NSRect rect = [super constrainBoundsRect:proposedBounds];
  NSView *docView = self.documentView;
  if (!docView) return rect;

  NSRect docFrame = docView.frame;
  if (docFrame.size.width < rect.size.width) {
    rect.origin.x = (docFrame.size.width - rect.size.width) / 2.0;
  }
  if (docFrame.size.height < rect.size.height) {
    rect.origin.y = (docFrame.size.height - rect.size.height) / 2.0;
  }
  return rect;
}
@end

@interface AnnotationCanvasView
    : NSView <NSTextViewDelegate, InlineTextViewDelegate> {
  CGImageRef _image;
  std::vector<std::shared_ptr<Annotation>> _annotations;
  std::vector<std::shared_ptr<Annotation>> _redoStack;
  std::shared_ptr<Annotation> _activeAnnotation;
  NSPoint _panStartWindowLoc;
  NSPoint _clipStartOrigin;
  BOOL _isPanning;
  InlineAnnotationTextView *_activeTextView;
  NSPoint _textStartPoint;
}

@property(nonatomic) AnnotationTool currentTool;
@property(nonatomic, readonly) BOOL isEditingText;

- (instancetype)initWithFrame:(NSRect)frame image:(CGImageRef)image;
- (CGImageRef)createAnnotatedCGImage;
- (BOOL)canUndo;
- (BOOL)canRedo;
- (void)undo;
- (void)redo;
- (void)commitCurrentTextAnnotation;
- (void)cancelCurrentTextAnnotation;
@end

@implementation AnnotationCanvasView

- (instancetype)initWithFrame:(NSRect)frame image:(CGImageRef)image {
  self = [super initWithFrame:frame];
  if (self) {
    _image = CGImageRetain(image);
    _currentTool = AnnotationTool::FreeDraw;
    _isPanning = NO;
  }
  return self;
}

- (void)dealloc {
  if (_image) {
    CGImageRelease(_image);
    _image = nullptr;
  }
}

- (BOOL)acceptsFirstResponder {
  return _activeTextView == nil;
}

- (BOOL)isEditingText {
  return _activeTextView != nil;
}

- (void)resetCursorRects {
  [super resetCursorRects];
  if (_currentTool == AnnotationTool::Pan) {
    [self addCursorRect:self.bounds cursor:[NSCursor openHandCursor]];
  } else if (_currentTool == AnnotationTool::Text) {
    [self addCursorRect:self.bounds cursor:[NSCursor IBeamCursor]];
  } else {
    [self addCursorRect:self.bounds cursor:[NSCursor crosshairCursor]];
  }
}

- (void)drawRect:(NSRect)dirtyRect {
  [super drawRect:dirtyRect];
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (_image) {
    NSRect imgRect =
        NSMakeRect(0, 0, CGImageGetWidth(_image), CGImageGetHeight(_image));
    CGContextDrawImage(ctx, NSRectToCGRect(imgRect), _image);
  }

  for (const auto &ann : _annotations) {
    ann->draw();
  }
  if (_activeAnnotation) {
    _activeAnnotation->draw();
  }
}

- (void)startTextEditingAtPoint:(NSPoint)pt {
  _textStartPoint = pt;

  NSFont *font = [NSFont boldSystemFontOfSize:22.0];
  CGFloat singleLineHeight =
      ceil(font.ascender - font.descender + font.leading) + 4.0;
  CGFloat initialWidth = 140.0;
  CGFloat topY = pt.y + singleLineHeight / 2.0;

  NSRect initialFrame =
      NSMakeRect(pt.x, topY - singleLineHeight, initialWidth, singleLineHeight);

  InlineAnnotationTextView *tv =
      [[InlineAnnotationTextView alloc] initWithFrame:initialFrame];
  tv.inlineDelegate = self;
  tv.delegate = self;
  tv.drawsBackground = NO;
  tv.backgroundColor = [NSColor clearColor];
  tv.textColor = [NSColor redColor];
  tv.insertionPointColor = [NSColor redColor];
  tv.font = font;
  tv.typingAttributes = @{
    NSFontAttributeName : font,
    NSForegroundColorAttributeName : [NSColor redColor]
  };
  tv.textContainer.lineFragmentPadding = 0.0;
  tv.textContainerInset = NSZeroSize;
  tv.textContainer.widthTracksTextView = NO;
  tv.textContainer.containerSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
  tv.horizontallyResizable = YES;
  tv.verticallyResizable = YES;
  tv.autoresizingMask = NSViewNotSizable;
  tv.richText = NO;
  tv.allowsUndo = YES;

  _activeTextView = tv;
  [self addSubview:tv];
  [tv setSelectedRange:NSMakeRange(0, 0)];
  if (self.window) {
    [self.window makeFirstResponder:tv];
  }
}

- (void)updateTextViewFrame {
  if (!_activeTextView) return;
  NSString *str = _activeTextView.string;
  if (!str) str = @"";

  NSDictionary *attrs = @{
    NSFontAttributeName : [NSFont boldSystemFontOfSize:22.0],
    NSForegroundColorAttributeName : [NSColor redColor]
  };

  NSString *calcStr = str;
  if ([str hasSuffix:@"\n"] || str.length == 0) {
    calcStr = [str stringByAppendingString:@" "];
  }

  NSRect textBounds =
      [calcStr boundingRectWithSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)
                            options:NSStringDrawingUsesLineFragmentOrigin |
                                    NSStringDrawingUsesFontLeading
                         attributes:attrs];

  NSFont *font = [NSFont boldSystemFontOfSize:22.0];
  CGFloat singleLineHeight =
      ceil(font.ascender - font.descender + font.leading) + 4.0;
  CGFloat w = fmax(ceil(textBounds.size.width) + 20.0, 140.0);
  CGFloat h = fmax(ceil(textBounds.size.height) + 4.0, singleLineHeight);
  CGFloat topY = _textStartPoint.y + singleLineHeight / 2.0;

  NSRect newFrame = NSMakeRect(_textStartPoint.x, topY - h, w, h);
  [_activeTextView setFrame:newFrame];
}

- (void)textDidChange:(NSNotification *)notification {
  if (_activeTextView && notification.object == _activeTextView) {
    [self updateTextViewFrame];
  }
}

- (void)inlineTextViewDidCommit:(NSTextView *)textView {
  [self commitCurrentTextAnnotation];
}

- (void)inlineTextViewDidCancel:(NSTextView *)textView {
  [self cancelCurrentTextAnnotation];
}

- (void)commitCurrentTextAnnotation {
  if (!_activeTextView) return;

  NSString *rawText = _activeTextView.string;
  NSString *trimmed = [rawText
      stringByTrimmingCharactersInSet:[NSCharacterSet
                                          whitespaceAndNewlineCharacterSet]];

  if (trimmed.length > 0) {
    NSDictionary *attrs = @{
      NSFontAttributeName : [NSFont boldSystemFontOfSize:22.0],
      NSForegroundColorAttributeName : [NSColor redColor]
    };
    NSRect textBounds =
        [rawText boundingRectWithSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)
                              options:NSStringDrawingUsesLineFragmentOrigin |
                                      NSStringDrawingUsesFontLeading
                           attributes:attrs];
    NSFont *font = [NSFont boldSystemFontOfSize:22.0];
    CGFloat singleLineHeight =
        ceil(font.ascender - font.descender + font.leading) + 4.0;
    CGFloat w = ceil(textBounds.size.width);
    CGFloat h = ceil(textBounds.size.height);
    CGFloat topY = _textStartPoint.y + singleLineHeight / 2.0;
    NSRect finalRect = NSMakeRect(_textStartPoint.x, topY - h, w, h);

    auto ann = std::make_shared<TextAnnotation>(finalRect, rawText);
    _annotations.push_back(ann);
    _redoStack.clear();
  }

  [_activeTextView removeFromSuperview];
  _activeTextView = nil;
  if (self.window) {
    [self.window makeFirstResponder:self];
  }
  [self setNeedsDisplay:YES];
}

- (void)cancelCurrentTextAnnotation {
  if (!_activeTextView) return;
  [_activeTextView removeFromSuperview];
  _activeTextView = nil;
  if (self.window) {
    [self.window makeFirstResponder:self];
  }
  [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
  if (_currentTool == AnnotationTool::Pan) {
    if (_activeTextView) {
      [self commitCurrentTextAnnotation];
    }
    _isPanning = YES;
    _panStartWindowLoc = event.locationInWindow;
    _clipStartOrigin = self.enclosingScrollView.contentView.bounds.origin;
    [[NSCursor closedHandCursor] push];
    return;
  }

  NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];

  if (_currentTool == AnnotationTool::Text) {
    if (_activeTextView) {
      NSPoint ptInTV = [_activeTextView convertPoint:event.locationInWindow
                                            fromView:nil];
      if (NSPointInRect(ptInTV, _activeTextView.bounds)) {
        return;
      }
      [self commitCurrentTextAnnotation];
      return;
    }
    [self startTextEditingAtPoint:pt];
    return;
  }

  if (_activeTextView) {
    [self commitCurrentTextAnnotation];
  }

  if (_currentTool == AnnotationTool::FreeDraw) {
    auto ann = std::make_shared<PathAnnotation>();
    [ann->path moveToPoint:pt];
    _activeAnnotation = ann;
  } else if (_currentTool == AnnotationTool::Rectangle) {
    auto ann = std::make_shared<RectAnnotation>();
    ann->startPoint = pt;
    ann->rect = NSMakeRect(pt.x, pt.y, 0, 0);
    _activeAnnotation = ann;
  } else if (_currentTool == AnnotationTool::Arrow) {
    auto ann = std::make_shared<ArrowAnnotation>();
    ann->start = pt;
    ann->end = pt;
    _activeAnnotation = ann;
  }
  [self setNeedsDisplay:YES];
}

- (void)mouseDragged:(NSEvent *)event {
  if (_currentTool == AnnotationTool::Pan && _isPanning) {
    NSPoint curWinLoc = event.locationInWindow;
    CGFloat dx = curWinLoc.x - _panStartWindowLoc.x;
    CGFloat dy = curWinLoc.y - _panStartWindowLoc.y;
    NSClipView *clipView = self.enclosingScrollView.contentView;
    if (clipView) {
      NSPoint newOrigin =
          NSMakePoint(_clipStartOrigin.x - dx, _clipStartOrigin.y - dy);
      NSRect constrained = [clipView
          constrainBoundsRect:NSMakeRect(newOrigin.x, newOrigin.y,
                                         clipView.bounds.size.width,
                                         clipView.bounds.size.height)];
      [clipView scrollToPoint:constrained.origin];
      [self.enclosingScrollView reflectScrolledClipView:clipView];
    }
    return;
  }

  if (!_activeAnnotation) return;
  NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];

  if (_currentTool == AnnotationTool::FreeDraw) {
    auto ann = std::static_pointer_cast<PathAnnotation>(_activeAnnotation);
    [ann->path lineToPoint:pt];
  } else if (_currentTool == AnnotationTool::Rectangle) {
    auto ann = std::static_pointer_cast<RectAnnotation>(_activeAnnotation);
    CGFloat x = fmin(ann->startPoint.x, pt.x);
    CGFloat y = fmin(ann->startPoint.y, pt.y);
    CGFloat w = std::fabs(pt.x - ann->startPoint.x);
    CGFloat h = std::fabs(pt.y - ann->startPoint.y);
    ann->rect = NSMakeRect(x, y, w, h);
  } else if (_currentTool == AnnotationTool::Arrow) {
    auto ann = std::static_pointer_cast<ArrowAnnotation>(_activeAnnotation);
    ann->end = pt;
  }
  [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
  if (_currentTool == AnnotationTool::Pan && _isPanning) {
    _isPanning = NO;
    [NSCursor pop];
    return;
  }

  if (_activeAnnotation) {
    _annotations.push_back(_activeAnnotation);
    _redoStack.clear();
    _activeAnnotation = nullptr;
    [self setNeedsDisplay:YES];
  }
}

- (BOOL)canUndo {
  return !_annotations.empty() || _activeTextView != nil;
}

- (BOOL)canRedo {
  return !_redoStack.empty();
}

- (void)undo {
  if (_activeTextView) {
    [self commitCurrentTextAnnotation];
  }
  if (!_annotations.empty()) {
    _redoStack.push_back(_annotations.back());
    _annotations.pop_back();
    [self setNeedsDisplay:YES];
  }
}

- (void)redo {
  if (_activeTextView) {
    [self commitCurrentTextAnnotation];
  }
  if (!_redoStack.empty()) {
    _annotations.push_back(_redoStack.back());
    _redoStack.pop_back();
    [self setNeedsDisplay:YES];
  }
}

- (void)scrollWheel:(NSEvent *)event {
  NSScrollView *scrollView = self.enclosingScrollView;
  if (!scrollView) {
    [super scrollWheel:event];
    return;
  }

  CGFloat delta = event.scrollingDeltaY;
  if (event.hasPreciseScrollingDeltas) {
    delta *= 0.005;
  } else {
    delta *= 0.05;
  }

  if (std::fabs(delta) < 0.0001) {
    return;
  }

  CGFloat currentMag = scrollView.magnification;
  CGFloat newMag = currentMag + delta;
  newMag = fmax(scrollView.minMagnification,
                fmin(newMag, scrollView.maxMagnification));

  if (std::fabs(newMag - currentMag) > 0.001) {
    NSPoint mouseLocInWindow = event.locationInWindow;
    NSPoint mouseLocInView = [self convertPoint:mouseLocInWindow fromView:nil];
    [scrollView setMagnification:newMag centeredAtPoint:mouseLocInView];
  }
}

- (CGImageRef)createAnnotatedCGImage {
  [self commitCurrentTextAnnotation];
  if (!_image) return nullptr;

  size_t w = CGImageGetWidth(_image);
  size_t h = CGImageGetHeight(_image);

  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      nullptr, w, h, 8, 4 * w, colorSpace,
      static_cast<uint32_t>(kCGImageAlphaPremultipliedLast) |
          kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(colorSpace);
  if (!ctx) return nullptr;

  CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), _image);

  NSGraphicsContext *nsCtx =
      [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:nsCtx];

  for (const auto &ann : _annotations) {
    ann->draw();
  }

  [NSGraphicsContext restoreGraphicsState];

  CGImageRef result = CGBitmapContextCreateImage(ctx);
  CGContextRelease(ctx);
  return result;
}

@end

static NSString *const kToolbarItemPan = @"ToolbarItemPan";
static NSString *const kToolbarItemFreeDraw = @"ToolbarItemFreeDraw";
static NSString *const kToolbarItemRectangle = @"ToolbarItemRectangle";
static NSString *const kToolbarItemArrow = @"ToolbarItemArrow";
static NSString *const kToolbarItemText = @"ToolbarItemText";
static NSString *const kToolbarItemUndo = @"ToolbarItemUndo";
static NSString *const kToolbarItemRedo = @"ToolbarItemRedo";
static NSString *const kToolbarItemSave = @"ToolbarItemSave";
static NSString *const kToolbarItemCopy = @"ToolbarItemCopy";

static NSMutableArray *gActiveAnnotationControllers = nil;

@interface AnnotationWindowController
    : NSWindowController <NSToolbarDelegate, NSWindowDelegate>
@property(nonatomic, strong) AnnotationCanvasView *canvasView;
@property(nonatomic, assign) BOOL sessionFinished;
@property(nonatomic, copy) void (^sessionCompletionHandler)(void);

- (instancetype)initWithImage:(CGImageRef)image;
- (void)finishSession;
- (void)undoAction:(id)sender;
- (void)redoAction:(id)sender;
- (void)saveAction:(id)sender;
- (void)copyAction:(id)sender;
- (void)closeSession;
@end

@interface AnnotationWindow : NSWindow
@end

@implementation AnnotationWindow
- (BOOL)canBecomeKeyWindow {
  return YES;
}
- (BOOL)canBecomeMainWindow {
  return YES;
}
- (void)keyDown:(NSEvent *)event {
  if (event.keyCode == 53) {  // ESC
    if ([self.windowController
            isKindOfClass:[AnnotationWindowController class]]) {
      AnnotationWindowController *wc =
          (AnnotationWindowController *)self.windowController;
      if (wc.canvasView.isEditingText) {
        [wc.canvasView cancelCurrentTextAnnotation];
        return;
      }
      [wc closeSession];
      return;
    }
  }
  [super keyDown:event];
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
  NSUInteger flags =
      event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
  if ([self.windowController
          isKindOfClass:[AnnotationWindowController class]]) {
    AnnotationWindowController *wc =
        (AnnotationWindowController *)self.windowController;

    if (wc.canvasView.isEditingText &&
        [self.firstResponder isKindOfClass:[NSTextView class]]) {
      if ((flags & NSEventModifierFlagCommand) &&
          (event.keyCode == 36 || event.keyCode == 76)) {
        [wc.canvasView commitCurrentTextAnnotation];
        return YES;
      }
      NSString *chars = [[event charactersIgnoringModifiers] lowercaseString];
      if ((flags & NSEventModifierFlagCommand) &&
          [chars isEqualToString:@"s"]) {
        [wc.canvasView commitCurrentTextAnnotation];
        [wc saveAction:nil];
        return YES;
      }
      return [super performKeyEquivalent:event];
    }

    NSString *chars = [[event charactersIgnoringModifiers] lowercaseString];

    if ((flags & NSEventModifierFlagCommand) &&
        (flags & NSEventModifierFlagShift)) {
      if ([chars isEqualToString:@"z"]) {
        [wc redoAction:nil];
        return YES;
      }
    } else if (flags & NSEventModifierFlagCommand) {
      if ([chars isEqualToString:@"z"]) {
        [wc undoAction:nil];
        return YES;
      } else if ([chars isEqualToString:@"y"]) {
        [wc redoAction:nil];
        return YES;
      } else if ([chars isEqualToString:@"s"]) {
        [wc saveAction:nil];
        return YES;
      } else if ([chars isEqualToString:@"c"]) {
        [wc copyAction:nil];
        return YES;
      }
    }
  }
  return [super performKeyEquivalent:event];
}
@end

@implementation AnnotationWindowController {
  BOOL _windowIsClosing;
}

- (instancetype)initWithImage:(CGImageRef)image {
  CGFloat imgW = (CGFloat)CGImageGetWidth(image);
  CGFloat imgH = (CGFloat)CGImageGetHeight(image);

  NSRect screenRect = [NSScreen mainScreen] ? [NSScreen mainScreen].visibleFrame
                                            : NSMakeRect(0, 0, 1440, 900);
  CGFloat maxWinW = screenRect.size.width * 0.85;
  CGFloat maxWinH = screenRect.size.height * 0.85;
  maxWinW = fmax(maxWinW, 480.0);
  maxWinH = fmax(maxWinH, 360.0);

  NSRect winRect = NSMakeRect(0, 0, maxWinW, maxWinH);
  NSUInteger styleMask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                         NSWindowStyleMaskMiniaturizable |
                         NSWindowStyleMaskResizable;

  AnnotationWindow *window =
      [[AnnotationWindow alloc] initWithContentRect:winRect styleMask:styleMask
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
  [window setReleasedWhenClosed:NO];
  window.minSize = NSMakeSize(480.0, 360.0);
  [window center];
  window.title = @"";
  window.titleVisibility = NSWindowTitleHidden;

  self = [super initWithWindow:window];
  if (self) {
    window.windowController = self;
    window.delegate = self;

    NSScrollView *scrollView =
        [[NSScrollView alloc] initWithFrame:window.contentView.bounds];
    scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scrollView.hasVerticalScroller = YES;
    scrollView.hasHorizontalScroller = YES;
    scrollView.allowsMagnification = YES;
    scrollView.minMagnification = 0.05;
    scrollView.maxMagnification = 5.0;
    scrollView.drawsBackground = YES;
    scrollView.backgroundColor = [NSColor windowBackgroundColor];

    CenteringClipView *clipView =
        [[CenteringClipView alloc] initWithFrame:scrollView.bounds];
    clipView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scrollView.contentView = clipView;

    _canvasView =
        [[AnnotationCanvasView alloc] initWithFrame:NSMakeRect(0, 0, imgW, imgH)
                                              image:image];
    scrollView.documentView = _canvasView;
    [window.contentView addSubview:scrollView];

    NSToolbar *toolbar =
        [[NSToolbar alloc] initWithIdentifier:@"AnnotationToolbar"];
    toolbar.delegate = self;
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;
    toolbar.allowsUserCustomization = NO;
    window.toolbar = toolbar;
    [toolbar setSelectedItemIdentifier:kToolbarItemFreeDraw];

    // Fit image to viewport with padding if image is larger than available area
    CGFloat padding = 40.0;
    CGFloat availW = fmax(scrollView.bounds.size.width - padding, 100.0);
    CGFloat availH = fmax(scrollView.bounds.size.height - padding, 100.0);

    if (imgW > availW || imgH > availH) {
      CGFloat scaleW = availW / imgW;
      CGFloat scaleH = availH / imgH;
      CGFloat fitScale = fmin(scaleW, scaleH);
      if (fitScale < scrollView.minMagnification) {
        scrollView.minMagnification = fmax(0.01, fitScale * 0.5);
      }
      scrollView.magnification = fitScale;
    } else {
      scrollView.magnification = 1.0;
    }

    _sessionFinished = NO;
    _windowIsClosing = NO;
  }
  return self;
}

- (void)windowWillClose:(NSNotification *)notification {
  (void)notification;
  _windowIsClosing = YES;
  [self finishSession];
}

- (void)closeSession {
  [self finishSession];
}

- (void)finishSession {
  if (_sessionFinished) return;
  _sessionFinished = YES;

  // Dropping the keep-alive below can release the last reference to us.
  AnnotationWindowController *keepAlive = self;

  NSWindow *win = self.window;
  win.delegate = nil;
  win.toolbar.delegate = nil;
  if (!_windowIsClosing) {
    [win orderOut:nil];
    [win close];
  }
  win.windowController = nil;

  void (^completion)(void) = self.sessionCompletionHandler;
  self.sessionCompletionHandler = nil;
  [gActiveAnnotationControllers removeObjectIdenticalTo:self];

  if (completion) completion();
  (void)keepAlive;
}

- (void)selectTool:(NSToolbarItem *)sender {
  [_canvasView commitCurrentTextAnnotation];
  if ([sender.itemIdentifier isEqualToString:kToolbarItemPan]) {
    _canvasView.currentTool = AnnotationTool::Pan;
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemFreeDraw]) {
    _canvasView.currentTool = AnnotationTool::FreeDraw;
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemRectangle]) {
    _canvasView.currentTool = AnnotationTool::Rectangle;
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemArrow]) {
    _canvasView.currentTool = AnnotationTool::Arrow;
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemText]) {
    _canvasView.currentTool = AnnotationTool::Text;
  }
  [self.window invalidateCursorRectsForView:_canvasView];
}

- (void)undoAction:(id)sender {
  [_canvasView commitCurrentTextAnnotation];
  [_canvasView undo];
}

- (void)redoAction:(id)sender {
  [_canvasView commitCurrentTextAnnotation];
  [_canvasView redo];
}

- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
  if ([item.itemIdentifier isEqualToString:kToolbarItemUndo]) {
    return [_canvasView canUndo];
  } else if ([item.itemIdentifier isEqualToString:kToolbarItemRedo]) {
    return [_canvasView canRedo];
  }
  return YES;
}

- (void)saveAction:(id)sender {
  [_canvasView commitCurrentTextAnnotation];
  CGImageRef finalImage = [_canvasView createAnnotatedCGImage];
  if (finalImage) {
    std::string filename = GenerateScreenshotFilename();
    NSString *fileNameNS = [NSString stringWithUTF8String:filename.c_str()];
    NSString *saveDir =
        [PreferencesManager sharedManager].resolvedSaveDirectory;
    [[NSFileManager defaultManager] createDirectoryAtPath:saveDir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    NSString *fullPath = [saveDir stringByAppendingPathComponent:fileNameNS];
    NSURL *fileURL = [NSURL fileURLWithPath:fullPath];

    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)fileURL, CFSTR("public.png"), 1, nullptr);
    if (dest) {
      CGImageDestinationAddImage(dest, finalImage, nullptr);
      bool ok = CGImageDestinationFinalize(dest);
      CFRelease(dest);
      if (ok) {
        fmt::print("Saved annotated screenshot to {}\n", [fullPath UTF8String]);
      } else {
        fmt::print(stderr, "Failed to save screenshot to {}\n",
                   [fullPath UTF8String]);
      }
    }
    CGImageRelease(finalImage);
  }
  [self finishSession];
}

- (void)copyAction:(id)sender {
  [_canvasView commitCurrentTextAnnotation];
  CGImageRef finalImage = [_canvasView createAnnotatedCGImage];
  if (finalImage) {
    NSBitmapImageRep *rep =
        [[NSBitmapImageRep alloc] initWithCGImage:finalImage];
    NSData *pngData = [rep representationUsingType:NSBitmapImageFileTypePNG
                                        properties:@{}];
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setData:pngData forType:NSPasteboardTypePNG];

    NSImage *nsImage = [[NSImage alloc]
        initWithCGImage:finalImage
                   size:NSMakeSize(CGImageGetWidth(finalImage),
                                   CGImageGetHeight(finalImage))];
    [pb writeObjects:@[ nsImage ]];

    CGImageRelease(finalImage);
    fmt::print("Copied annotated screenshot to clipboard\n");
  }
  [self finishSession];
}

#pragma mark - NSToolbarDelegate

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:
    (NSToolbar *)toolbar {
  return @[
    kToolbarItemUndo, kToolbarItemRedo, NSToolbarFlexibleSpaceItemIdentifier,
    kToolbarItemPan, kToolbarItemFreeDraw, kToolbarItemRectangle,
    kToolbarItemArrow, kToolbarItemText, NSToolbarFlexibleSpaceItemIdentifier,
    kToolbarItemSave, kToolbarItemCopy
  ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:
    (NSToolbar *)toolbar {
  return @[
    kToolbarItemUndo, kToolbarItemRedo, NSToolbarFlexibleSpaceItemIdentifier,
    kToolbarItemPan, kToolbarItemFreeDraw, kToolbarItemRectangle,
    kToolbarItemArrow, kToolbarItemText, NSToolbarFlexibleSpaceItemIdentifier,
    kToolbarItemSave, kToolbarItemCopy
  ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarSelectableItemIdentifiers:
    (NSToolbar *)toolbar {
  return @[
    kToolbarItemPan, kToolbarItemFreeDraw, kToolbarItemRectangle,
    kToolbarItemArrow, kToolbarItemText
  ];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSToolbarItemIdentifier)itemIdentifier
    willBeInsertedIntoToolbar:(BOOL)flag {
  NSToolbarItem *item =
      [[NSToolbarItem alloc] initWithItemIdentifier:itemIdentifier];

  if ([itemIdentifier isEqualToString:kToolbarItemPan]) {
    item.label = @"Pan";
    item.toolTip = @"Pan";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"hand.raised"
                             accessibilityDescription:@"Pan"];
    }
    item.target = self;
    item.action = @selector(selectTool:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemFreeDraw]) {
    item.label = @"Draw";
    item.toolTip = @"Draw";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"pencil"
                             accessibilityDescription:@"Draw"];
    }
    item.target = self;
    item.action = @selector(selectTool:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemRectangle]) {
    item.label = @"Rectangle";
    item.toolTip = @"Rectangle";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"rectangle"
                             accessibilityDescription:@"Rectangle"];
    }
    item.target = self;
    item.action = @selector(selectTool:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemArrow]) {
    item.label = @"Arrow";
    item.toolTip = @"Arrow";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"arrow.up.right"
                             accessibilityDescription:@"Arrow"];
    }
    item.target = self;
    item.action = @selector(selectTool:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemText]) {
    item.label = @"Text";
    item.toolTip = @"Text";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"textformat"
                             accessibilityDescription:@"Text"];
    }
    item.target = self;
    item.action = @selector(selectTool:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemUndo]) {
    item.label = @"Undo";
    item.toolTip = @"Undo";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"arrow.uturn.backward"
                             accessibilityDescription:@"Undo"];
    }
    item.target = self;
    item.action = @selector(undoAction:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemRedo]) {
    item.label = @"Redo";
    item.toolTip = @"Redo";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"arrow.uturn.forward"
                             accessibilityDescription:@"Redo"];
    }
    item.target = self;
    item.action = @selector(redoAction:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemSave]) {
    item.label = @"Save";
    item.toolTip = @"Save";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"square.and.arrow.down"
                             accessibilityDescription:@"Save"];
    }
    item.target = self;
    item.action = @selector(saveAction:);
  } else if ([itemIdentifier isEqualToString:kToolbarItemCopy]) {
    item.label = @"Copy";
    item.toolTip = @"Copy";
    if (@available(macOS 11.0, *)) {
      item.image = [NSImage imageWithSystemSymbolName:@"doc.on.doc"
                             accessibilityDescription:@"Copy"];
    }
    item.target = self;
    item.action = @selector(copyAction:);
  }

  return item;
}

@end

void AnnotateImage(CGImageRef image, void (^completion)(void)) {
  if (!image) {
    if (completion) completion();
    return;
  }

  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];

    AnnotationWindowController *controller =
        [[AnnotationWindowController alloc] initWithImage:image];
    controller.sessionCompletionHandler = completion;

    if (!gActiveAnnotationControllers) {
      gActiveAnnotationControllers = [NSMutableArray array];
    }
    [gActiveAnnotationControllers addObject:controller];

    [controller showWindow:nil];
    [controller.window makeKeyAndOrderFront:nil];
  }
}
