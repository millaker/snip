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
  CGFloat thickness;
  NSColor *color;

  PathAnnotation(CGFloat t = 4.0, NSColor *c = nil)
      : thickness(t), color(c ? c : [NSColor redColor]) {
    path = [NSBezierPath bezierPath];
    [path setLineWidth:thickness];
    [path setLineCapStyle:NSLineCapStyleRound];
    [path setLineJoinStyle:NSLineJoinStyleRound];
  }

  void draw() const override {
    [(color ? color : [NSColor redColor]) setStroke];
    [path stroke];
  }
};

struct RectAnnotation : Annotation {
  NSPoint startPoint;
  NSRect rect;
  CGFloat thickness;
  NSColor *color;

  RectAnnotation(CGFloat t = 4.0, NSColor *c = nil)
      : thickness(t), color(c ? c : [NSColor redColor]) {}

  void draw() const override {
    [(color ? color : [NSColor redColor]) setStroke];
    NSBezierPath *path = [NSBezierPath bezierPathWithRect:rect];
    [path setLineWidth:thickness];
    [path setLineJoinStyle:NSLineJoinStyleMiter];
    [path stroke];
  }
};

struct ArrowAnnotation : Annotation {
  NSPoint start;
  NSPoint end;
  CGFloat thickness;
  NSColor *color;

  ArrowAnnotation(CGFloat t = 4.0, NSColor *c = nil)
      : thickness(t), color(c ? c : [NSColor redColor]) {}

  void draw() const override {
    CGFloat dx = end.x - start.x;
    CGFloat dy = end.y - start.y;
    CGFloat length = std::hypot(dx, dy);
    if (length < 1.0) return;

    CGFloat ux = dx / length;
    CGFloat uy = dy / length;
    CGFloat nx = -uy;
    CGFloat ny = ux;

    // Proportional arrowhead sizing based on stroke thickness
    CGFloat headLength = fmax(10.0, thickness * 3.5);
    CGFloat headWidth = fmax(6.0, thickness * 2.0);

    // Terminate shaft before arrowhead tip so round cap doesn't protrude past
    // tip
    CGFloat shaftEndLength = fmax(0.0, length - headLength * 0.7);
    NSPoint shaftEnd = NSMakePoint(start.x + shaftEndLength * ux,
                                   start.y + shaftEndLength * uy);

    NSColor *drawColor = color ? color : [NSColor redColor];
    [drawColor setStroke];
    [drawColor setFill];

    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setLineWidth:thickness];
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

  TextAnnotation(NSRect r, NSString *t, NSFont *f = nil, NSColor *c = nil)
      : rect(r),
        text([t copy]),
        font(f ? f : [NSFont boldSystemFontOfSize:22.0]),
        color(c ? c : [NSColor redColor]) {}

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

@protocol CustomizationPopoverHost <NSObject>
- (void)dismissCustomizationPopover;
@end

@interface ColorSwatchButton : NSButton
@property(nonatomic, strong) NSColor *swatchColor;
@property(nonatomic, assign) BOOL isSwatchSelected;
- (instancetype)initWithColor:(NSColor *)color;
@end

@implementation ColorSwatchButton
- (instancetype)initWithColor:(NSColor *)color {
  self = [super initWithFrame:NSMakeRect(0, 0, 22, 22)];
  if (self) {
    _swatchColor = color;
    self.buttonType = NSButtonTypeMomentaryChange;
    self.bordered = NO;
    self.title = @"";
  }
  return self;
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  [NSGraphicsContext saveGraphicsState];
  NSRect bounds = self.bounds;
  NSRect circleRect = NSInsetRect(bounds, 2.0, 2.0);
  NSBezierPath *path = [NSBezierPath bezierPathWithOvalInRect:circleRect];
  [_swatchColor setFill];
  [path fill];

  // Subtle border for light colors (like white)
  [[NSColor colorWithWhite:0.0 alpha:0.2] setStroke];
  [path setLineWidth:0.8];
  [path stroke];

  if (_isSwatchSelected) {
    NSRect ringRect = NSInsetRect(bounds, 0.5, 0.5);
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:ringRect];
    [[NSColor colorWithWhite:0.3 alpha:0.9] setStroke];
    [ring setLineWidth:2.0];
    [ring stroke];
  }
  [NSGraphicsContext restoreGraphicsState];
}
@end

@interface RealSizeIndicatorView : NSView
@property(nonatomic, assign) AnnotationTool tool;
@property(nonatomic, assign) CGFloat sizeValue;
@property(nonatomic, strong) NSColor *indicatorColor;
@end

@implementation RealSizeIndicatorView
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  [NSGraphicsContext saveGraphicsState];
  NSRect bounds = self.bounds;

  NSBezierPath *bgPath = [NSBezierPath bezierPathWithRoundedRect:bounds
                                                         xRadius:6.0
                                                         yRadius:6.0];
  [[NSColor controlBackgroundColor] setFill];
  [bgPath fill];
  [[NSColor separatorColor] setStroke];
  [bgPath setLineWidth:1.0];
  [bgPath stroke];

  NSColor *drawColor =
      _indicatorColor ? _indicatorColor : [NSColor systemRedColor];

  if (_tool == AnnotationTool::Text) {
    CGFloat fontSize = _sizeValue > 0 ? _sizeValue : 22.0;
    CGFloat displayFontSize = fmin(fontSize, bounds.size.height - 12.0);
    NSFont *font = [NSFont boldSystemFontOfSize:displayFontSize];
    NSDictionary *attrs = @{
      NSFontAttributeName : font,
      NSForegroundColorAttributeName : drawColor
    };
    NSString *sample = @"Aa";
    NSSize strSize = [sample sizeWithAttributes:attrs];
    NSRect textRect = NSMakeRect((bounds.size.width - strSize.width) / 2.0,
                                 (bounds.size.height - strSize.height) / 2.0,
                                 strSize.width, strSize.height);
    [sample drawInRect:textRect withAttributes:attrs];
  } else {
    CGFloat diameter = fmax(2.0, fmin(_sizeValue, bounds.size.height - 12.0));
    NSRect dotRect =
        NSMakeRect((bounds.size.width - diameter) / 2.0,
                   (bounds.size.height - diameter) / 2.0, diameter, diameter);
    NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:dotRect];
    [drawColor setFill];
    [dot fill];
  }
  [NSGraphicsContext restoreGraphicsState];
}
@end

@interface ToolCustomizationViewController : NSViewController
@property(nonatomic, assign) AnnotationTool currentTool;
@property(nonatomic, copy) void (^onConfigurationChanged)(void);
- (void)configureForTool:(AnnotationTool)tool;
@end

@implementation ToolCustomizationViewController {
  NSMutableArray<ColorSwatchButton *> *_swatchButtons;
  NSColorWell *_colorWell;
  NSSlider *_slider;
  NSTextField *_sizeTypeLabel;
  NSTextField *_sizeValueLabel;
  RealSizeIndicatorView *_indicatorView;
  NSArray<NSColor *> *_presetColors;
}

- (void)loadView {
  NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 270, 150)];
  self.view = view;

  _presetColors = @[
    [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19 alpha:1.0],  // Red
    [NSColor colorWithSRGBRed:1.00 green:0.58 blue:0.00 alpha:1.0],  // Orange
    [NSColor colorWithSRGBRed:1.00 green:0.80 blue:0.00 alpha:1.0],  // Yellow
    [NSColor colorWithSRGBRed:0.20 green:0.78 blue:0.35 alpha:1.0],  // Green
    [NSColor colorWithSRGBRed:0.00 green:0.48 blue:1.00 alpha:1.0],  // Blue
    [NSColor colorWithSRGBRed:0.69 green:0.32 blue:0.87 alpha:1.0],  // Purple
    [NSColor colorWithSRGBRed:1.00 green:1.00 blue:1.00 alpha:1.0],  // White
    [NSColor colorWithSRGBRed:0.00 green:0.00 blue:0.00 alpha:1.0]   // Black
  ];

  _swatchButtons = [NSMutableArray array];
  CGFloat startX = 14.0;
  CGFloat swatchY = 114.0;
  CGFloat swatchSize = 22.0;
  CGFloat spacing = 5.0;

  for (NSColor *color in _presetColors) {
    ColorSwatchButton *btn = [[ColorSwatchButton alloc] initWithColor:color];
    btn.frame = NSMakeRect(startX, swatchY, swatchSize, swatchSize);
    btn.target = self;
    btn.action = @selector(swatchClicked:);
    [view addSubview:btn];
    [_swatchButtons addObject:btn];
    startX += swatchSize + spacing;
  }

  _colorWell = [[NSColorWell alloc]
      initWithFrame:NSMakeRect(startX + 2.0, swatchY - 1.0, 24.0, 24.0)];
  _colorWell.target = self;
  _colorWell.action = @selector(colorWellChanged:);
  [view addSubview:_colorWell];

  // Separator
  NSBox *sep =
      [[NSBox alloc] initWithFrame:NSMakeRect(14.0, 102.0, 242.0, 1.0)];
  sep.boxType = NSBoxSeparator;
  [view addSubview:sep];

  // Size type label
  _sizeTypeLabel =
      [[NSTextField alloc] initWithFrame:NSMakeRect(14.0, 78.0, 90.0, 16.0)];
  _sizeTypeLabel.font = [NSFont systemFontOfSize:11.0
                                          weight:NSFontWeightMedium];
  _sizeTypeLabel.textColor = [NSColor secondaryLabelColor];
  _sizeTypeLabel.drawsBackground = NO;
  _sizeTypeLabel.bezeled = NO;
  _sizeTypeLabel.editable = NO;
  _sizeTypeLabel.selectable = NO;
  [view addSubview:_sizeTypeLabel];

  // Size value label
  _sizeValueLabel =
      [[NSTextField alloc] initWithFrame:NSMakeRect(104.0, 78.0, 60.0, 16.0)];
  _sizeValueLabel.font =
      [NSFont monospacedDigitSystemFontOfSize:11.0 weight:NSFontWeightRegular];
  _sizeValueLabel.alignment = NSTextAlignmentRight;
  _sizeValueLabel.textColor = [NSColor secondaryLabelColor];
  _sizeValueLabel.drawsBackground = NO;
  _sizeValueLabel.bezeled = NO;
  _sizeValueLabel.editable = NO;
  _sizeValueLabel.selectable = NO;
  [view addSubview:_sizeValueLabel];

  // Slider
  _slider =
      [[NSSlider alloc] initWithFrame:NSMakeRect(12.0, 48.0, 154.0, 24.0)];
  _slider.continuous = YES;
  _slider.target = self;
  _slider.action = @selector(sliderChanged:);
  [view addSubview:_slider];

  // Indicator view
  _indicatorView = [[RealSizeIndicatorView alloc]
      initWithFrame:NSMakeRect(176.0, 18.0, 80.0, 74.0)];
  [view addSubview:_indicatorView];

  [[NSNotificationCenter defaultCenter]
      addObserver:self
         selector:@selector(colorPanelChanged:)
             name:NSColorPanelColorDidChangeNotification
           object:nil];

  [self configureForTool:_currentTool];
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)colorPanelChanged:(NSNotification *)notification {
  if (_colorWell && _colorWell.isActive) {
    NSColorPanel *panel = (NSColorPanel *)notification.object;
    _colorWell.color = panel.color;
    [self applyColor:panel.color];
  }
}

- (void)configureForTool:(AnnotationTool)tool {
  _currentTool = tool;
  (void)self.view;
  PreferencesManager *pm = [PreferencesManager sharedManager];

  NSColor *curColor = nil;
  CGFloat curSize = 0.0;
  NSString *sizeTypeStr = @"";

  if (tool == AnnotationTool::FreeDraw) {
    curColor = pm.drawColor;
    curSize = pm.drawThickness;
    sizeTypeStr = @"Thickness";
    _slider.minValue = 1.0;
    _slider.maxValue = 30.0;
  } else if (tool == AnnotationTool::Rectangle) {
    curColor = pm.rectColor;
    curSize = pm.rectThickness;
    sizeTypeStr = @"Thickness";
    _slider.minValue = 1.0;
    _slider.maxValue = 30.0;
  } else if (tool == AnnotationTool::Arrow) {
    curColor = pm.arrowColor;
    curSize = pm.arrowThickness;
    sizeTypeStr = @"Thickness";
    _slider.minValue = 1.0;
    _slider.maxValue = 30.0;
  } else if (tool == AnnotationTool::Text) {
    curColor = pm.textColor;
    curSize = pm.textFontSize;
    sizeTypeStr = @"Font Size";
    _slider.minValue = 12.0;
    _slider.maxValue = 72.0;
  }

  _slider.doubleValue = curSize;
  _sizeTypeLabel.stringValue = sizeTypeStr;
  _sizeValueLabel.stringValue = [NSString stringWithFormat:@"%.0f pt", curSize];
  _colorWell.color = curColor;

  _indicatorView.tool = tool;
  _indicatorView.sizeValue = curSize;
  _indicatorView.indicatorColor = curColor;
  [_indicatorView setNeedsDisplay:YES];

  [self updateSwatchSelectionWithColor:curColor];
}

- (void)updateSwatchSelectionWithColor:(NSColor *)color {
  NSString *curHex = [PreferencesManager hexStringFromColor:color];
  for (ColorSwatchButton *btn in _swatchButtons) {
    NSString *btnHex = [PreferencesManager hexStringFromColor:btn.swatchColor];
    btn.isSwatchSelected =
        ([curHex caseInsensitiveCompare:btnHex] == NSOrderedSame);
    [btn setNeedsDisplay:YES];
  }
}

- (void)applyColor:(NSColor *)color {
  PreferencesManager *pm = [PreferencesManager sharedManager];
  if (_currentTool == AnnotationTool::FreeDraw) {
    pm.drawColor = color;
  } else if (_currentTool == AnnotationTool::Rectangle) {
    pm.rectColor = color;
  } else if (_currentTool == AnnotationTool::Arrow) {
    pm.arrowColor = color;
  } else if (_currentTool == AnnotationTool::Text) {
    pm.textColor = color;
  }

  _indicatorView.indicatorColor = color;
  [_indicatorView setNeedsDisplay:YES];
  [self updateSwatchSelectionWithColor:color];

  if (self.onConfigurationChanged) {
    self.onConfigurationChanged();
  }
}

- (void)swatchClicked:(ColorSwatchButton *)sender {
  _colorWell.color = sender.swatchColor;
  [self applyColor:sender.swatchColor];
}

- (void)colorWellChanged:(NSColorWell *)sender {
  [self applyColor:sender.color];
}

- (void)sliderChanged:(NSSlider *)sender {
  CGFloat val = round(sender.doubleValue);
  _sizeValueLabel.stringValue = [NSString stringWithFormat:@"%.0f pt", val];

  PreferencesManager *pm = [PreferencesManager sharedManager];
  if (_currentTool == AnnotationTool::FreeDraw) {
    pm.drawThickness = val;
  } else if (_currentTool == AnnotationTool::Rectangle) {
    pm.rectThickness = val;
  } else if (_currentTool == AnnotationTool::Arrow) {
    pm.arrowThickness = val;
  } else if (_currentTool == AnnotationTool::Text) {
    pm.textFontSize = val;
  }

  _indicatorView.sizeValue = val;
  [_indicatorView setNeedsDisplay:YES];

  if (self.onConfigurationChanged) {
    self.onConfigurationChanged();
  }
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

+ (NSCursor *)textCursorForFontSize:(CGFloat)fontSize;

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

+ (NSCursor *)textCursorForFontSize:(CGFloat)fontSize {
  CGFloat s = fmax(12.0, fmin(fontSize, 72.0));
  CGFloat h = s + 4.0;
  CGFloat w = fmax(12.0, fmin(24.0, s * 0.5));
  NSSize size = NSMakeSize(w, h);

  NSImage *cursorImg = [NSImage
       imageWithSize:size
             flipped:NO
      drawingHandler:^BOOL(NSRect dstRect) {
        (void)dstRect;
        CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
        CGFloat midX = w / 2.0;
        CGFloat serifW = fmax(6.0, w - 4.0);
        CGFloat leftX = midX - serifW / 2.0;
        CGFloat rightX = midX + serifW / 2.0;
        CGFloat topY = h - 2.0;
        CGFloat botY = 2.0;

        CGMutablePathRef path = CGPathCreateMutable();
        // Top serif
        CGPathMoveToPoint(path, NULL, leftX, topY);
        CGPathAddLineToPoint(path, NULL, rightX, topY);
        // Center stem
        CGPathMoveToPoint(path, NULL, midX, topY);
        CGPathAddLineToPoint(path, NULL, midX, botY);
        // Bottom serif
        CGPathMoveToPoint(path, NULL, leftX, botY);
        CGPathAddLineToPoint(path, NULL, rightX, botY);

        // Draw white outline
        CGContextSaveGState(ctx);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextSetLineWidth(ctx, 3.5);
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.95);
        CGContextAddPath(ctx, path);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);

        // Draw black core
        CGContextSaveGState(ctx);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextSetLineWidth(ctx, 1.5);
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 1.0);
        CGContextAddPath(ctx, path);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);

        CGPathRelease(path);
        return YES;
      }];

  return [[NSCursor alloc] initWithImage:cursorImg
                                 hotSpot:NSMakePoint(w / 2.0, h / 2.0)];
}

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

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  (void)event;
  return YES;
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
    CGFloat fontSize = [PreferencesManager sharedManager].textFontSize;
    [self addCursorRect:self.bounds
                 cursor:[AnnotationCanvasView textCursorForFontSize:fontSize]];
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

  CGFloat fontSize = [PreferencesManager sharedManager].textFontSize;
  NSColor *textColor = [PreferencesManager sharedManager].textColor;
  NSFont *font = [NSFont boldSystemFontOfSize:fontSize];
  CGFloat singleLineHeight =
      ceil(font.ascender - font.descender + font.leading) + 4.0;
  CGFloat initialWidth = fmax(140.0, fontSize * 6.0);
  CGFloat topY = pt.y + singleLineHeight / 2.0;

  NSRect initialFrame =
      NSMakeRect(pt.x, topY - singleLineHeight, initialWidth, singleLineHeight);

  InlineAnnotationTextView *tv =
      [[InlineAnnotationTextView alloc] initWithFrame:initialFrame];
  tv.inlineDelegate = self;
  tv.delegate = self;
  tv.drawsBackground = NO;
  tv.backgroundColor = [NSColor clearColor];
  tv.textColor = textColor;
  tv.insertionPointColor = textColor;
  tv.font = font;
  tv.typingAttributes =
      @{NSFontAttributeName : font, NSForegroundColorAttributeName : textColor};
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

  NSFont *font = _activeTextView.font ? _activeTextView.font
                                      : [NSFont boldSystemFontOfSize:22.0];
  NSColor *textColor = _activeTextView.textColor ? _activeTextView.textColor
                                                 : [NSColor systemRedColor];

  NSDictionary *attrs =
      @{NSFontAttributeName : font, NSForegroundColorAttributeName : textColor};

  NSString *calcStr = str;
  if ([str hasSuffix:@"\n"] || str.length == 0) {
    calcStr = [str stringByAppendingString:@" "];
  }

  NSRect textBounds =
      [calcStr boundingRectWithSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)
                            options:NSStringDrawingUsesLineFragmentOrigin |
                                    NSStringDrawingUsesFontLeading
                         attributes:attrs];

  CGFloat singleLineHeight =
      ceil(font.ascender - font.descender + font.leading) + 4.0;
  CGFloat w = fmax(ceil(textBounds.size.width) + 20.0,
                   fmax(140.0, font.pointSize * 6.0));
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
    NSFont *font = _activeTextView.font ? _activeTextView.font
                                        : [NSFont boldSystemFontOfSize:22.0];
    NSColor *textColor = _activeTextView.textColor ? _activeTextView.textColor
                                                   : [NSColor systemRedColor];

    NSDictionary *attrs = @{
      NSFontAttributeName : font,
      NSForegroundColorAttributeName : textColor
    };
    NSRect textBounds =
        [rawText boundingRectWithSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)
                              options:NSStringDrawingUsesLineFragmentOrigin |
                                      NSStringDrawingUsesFontLeading
                           attributes:attrs];
    CGFloat singleLineHeight =
        ceil(font.ascender - font.descender + font.leading) + 4.0;
    CGFloat w = ceil(textBounds.size.width);
    CGFloat h = ceil(textBounds.size.height);
    CGFloat topY = _textStartPoint.y + singleLineHeight / 2.0;
    NSRect finalRect = NSMakeRect(_textStartPoint.x, topY - h, w, h);

    auto ann =
        std::make_shared<TextAnnotation>(finalRect, rawText, font, textColor);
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
  if ([self.window.windowController
          conformsToProtocol:@protocol(CustomizationPopoverHost)]) {
    [(id<CustomizationPopoverHost>)
            self.window.windowController dismissCustomizationPopover];
  }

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
    }
    [self startTextEditingAtPoint:pt];
    return;
  }

  if (_activeTextView) {
    [self commitCurrentTextAnnotation];
  }

  if (_currentTool == AnnotationTool::FreeDraw) {
    CGFloat thickness = [PreferencesManager sharedManager].drawThickness;
    NSColor *color = [PreferencesManager sharedManager].drawColor;
    auto ann = std::make_shared<PathAnnotation>(thickness, color);
    [ann->path moveToPoint:pt];
    _activeAnnotation = ann;
  } else if (_currentTool == AnnotationTool::Rectangle) {
    CGFloat thickness = [PreferencesManager sharedManager].rectThickness;
    NSColor *color = [PreferencesManager sharedManager].rectColor;
    auto ann = std::make_shared<RectAnnotation>(thickness, color);
    ann->startPoint = pt;
    ann->rect = NSMakeRect(pt.x, pt.y, 0, 0);
    _activeAnnotation = ann;
  } else if (_currentTool == AnnotationTool::Arrow) {
    CGFloat thickness = [PreferencesManager sharedManager].arrowThickness;
    NSColor *color = [PreferencesManager sharedManager].arrowColor;
    auto ann = std::make_shared<ArrowAnnotation>(thickness, color);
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
    : NSWindowController <CustomizationPopoverHost,
                          NSToolbarDelegate,
                          NSWindowDelegate>
@property(nonatomic, strong) AnnotationCanvasView *canvasView;
@property(nonatomic, strong) NSPopover *customizationPopover;
@property(nonatomic, strong)
    ToolCustomizationViewController *customizationViewController;
@property(nonatomic, assign) BOOL sessionFinished;
@property(nonatomic, copy) void (^sessionCompletionHandler)(void);

- (instancetype)initWithImage:(CGImageRef)image;
- (void)finishSession;
- (void)undoAction:(id)sender;
- (void)redoAction:(id)sender;
- (void)saveAction:(id)sender;
- (void)copyAction:(id)sender;
- (void)closeSession;
- (void)dismissCustomizationPopover;
- (void)showCustomizationPopoverForTool:(AnnotationTool)tool
                        fromToolbarItem:(NSToolbarItem *)item;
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

  [self dismissCustomizationPopover];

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

- (void)dismissCustomizationPopover {
  if (_customizationPopover && _customizationPopover.isShown) {
    [_customizationPopover performClose:nil];
  }
}

- (NSView *)viewForToolbarItem:(NSToolbarItem *)item {
  if (!item) return self.window.contentView;
  if (item.view) return item.view;
  @try {
    id v = [item valueForKey:@"_view"];
    if ([v isKindOfClass:[NSView class]]) {
      return (NSView *)v;
    }
  } @catch (NSException *e) {}

  NSView *titlebarView = nil;
  for (NSView *sub in self.window.contentView.superview.subviews) {
    if ([NSStringFromClass([sub class]) containsString:@"Titlebar"] ||
        [NSStringFromClass([sub class]) containsString:@"Toolbar"]) {
      titlebarView = sub;
      break;
    }
  }

  if (titlebarView) {
    for (NSView *desc in [self allSubviewsOfView:titlebarView]) {
      if ([desc isKindOfClass:[NSButton class]] ||
          [desc isKindOfClass:[NSControl class]]) {
        if ([desc.toolTip isEqualToString:item.toolTip] ||
            [desc.accessibilityLabel isEqualToString:item.label] ||
            [desc.accessibilityTitle isEqualToString:item.label]) {
          return desc;
        }
      }
    }
  }
  return self.window.contentView;
}

- (NSArray<NSView *> *)allSubviewsOfView:(NSView *)view {
  NSMutableArray<NSView *> *result = [NSMutableArray array];
  for (NSView *sub in view.subviews) {
    [result addObject:sub];
    [result addObjectsFromArray:[self allSubviewsOfView:sub]];
  }
  return result;
}

- (void)showCustomizationPopoverForTool:(AnnotationTool)tool
                        fromToolbarItem:(NSToolbarItem *)item {
  if (!_customizationPopover) {
    _customizationPopover = [[NSPopover alloc] init];
    _customizationPopover.behavior = NSPopoverBehaviorTransient;
    _customizationViewController =
        [[ToolCustomizationViewController alloc] init];
    __weak AnnotationWindowController *weakSelf = self;
    _customizationViewController.onConfigurationChanged = ^{
      if (weakSelf.canvasView) {
        [weakSelf.window invalidateCursorRectsForView:weakSelf.canvasView];
        [weakSelf.canvasView setNeedsDisplay:YES];
      }
    };
    _customizationPopover.contentViewController = _customizationViewController;
  }

  [_customizationViewController configureForTool:tool];

  NSView *anchorView = [self viewForToolbarItem:item];
  if (anchorView && anchorView.window) {
    if (_customizationPopover.isShown) {
      [_customizationPopover close];
    }
    NSRect anchorRect = anchorView.bounds;
    if (anchorView == self.window.contentView) {
      anchorRect = NSMakeRect(self.window.contentView.bounds.size.width / 2.0,
                              self.window.contentView.bounds.size.height - 2.0,
                              1.0, 1.0);
    }
    [_customizationPopover showRelativeToRect:anchorRect ofView:anchorView
                                preferredEdge:NSRectEdgeMinY];
  }
}

- (void)selectTool:(NSToolbarItem *)sender {
  [_canvasView commitCurrentTextAnnotation];
  if ([sender.itemIdentifier isEqualToString:kToolbarItemPan]) {
    _canvasView.currentTool = AnnotationTool::Pan;
    [self dismissCustomizationPopover];
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemFreeDraw]) {
    _canvasView.currentTool = AnnotationTool::FreeDraw;
    [self showCustomizationPopoverForTool:AnnotationTool::FreeDraw
                          fromToolbarItem:sender];
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemRectangle]) {
    _canvasView.currentTool = AnnotationTool::Rectangle;
    [self showCustomizationPopoverForTool:AnnotationTool::Rectangle
                          fromToolbarItem:sender];
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemArrow]) {
    _canvasView.currentTool = AnnotationTool::Arrow;
    [self showCustomizationPopoverForTool:AnnotationTool::Arrow
                          fromToolbarItem:sender];
  } else if ([sender.itemIdentifier isEqualToString:kToolbarItemText]) {
    _canvasView.currentTool = AnnotationTool::Text;
    [self showCustomizationPopoverForTool:AnnotationTool::Text
                          fromToolbarItem:sender];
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
