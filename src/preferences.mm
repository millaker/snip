#import "preferences.hh"
#import <ServiceManagement/ServiceManagement.h>
#import "hotkey_manager.hh"

NSString *const kSnipHotkeyChangedNotification =
    @"SnipHotkeyChangedNotification";
NSString *const kSnipSaveDirectoryChangedNotification =
    @"SnipSaveDirectoryChangedNotification";

static NSString *const kPrefSaveDirectoryKey = @"snip_save_directory";
static NSString *const kPrefDrawThicknessKey = @"snip_draw_thickness";
static NSString *const kPrefDrawColorKey = @"snip_draw_color";
static NSString *const kPrefRectThicknessKey = @"snip_rect_thickness";
static NSString *const kPrefRectColorKey = @"snip_rect_color";
static NSString *const kPrefArrowThicknessKey = @"snip_arrow_thickness";
static NSString *const kPrefArrowColorKey = @"snip_arrow_color";
static NSString *const kPrefTextFontSizeKey = @"snip_text_font_size";
static NSString *const kPrefTextColorKey = @"snip_text_color";
static NSString *gSaveDirOverride = nil;

void SetSaveDirectoryOverride(const std::string &dir) {
  if (!dir.empty()) {
    gSaveDirOverride = [NSString stringWithUTF8String:dir.c_str()];
  }
}

@implementation PreferencesManager

+ (instancetype)sharedManager {
  static PreferencesManager *instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{ instance = [[PreferencesManager alloc] init]; });
  return instance;
}

+ (NSString *)defaultSaveDirectory {
  NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDesktopDirectory,
                                                       NSUserDomainMask, YES);
  if (paths.count > 0) {
    return paths.firstObject;
  }
  return [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
}

+ (NSString *)hexStringFromColor:(NSColor *)color {
  if (!color) return @"#FF3B30";
  NSColor *rgbColor =
      [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
  if (!rgbColor) rgbColor = color;
  CGFloat r = 0, g = 0, b = 0, a = 1.0;
  @try {
    [rgbColor getRed:&r green:&g blue:&b alpha:&a];
  } @catch (NSException *exception) {
    return @"#FF3B30";
  }
  return [NSString stringWithFormat:@"#%02X%02X%02X", (int)lround(r * 255.0),
                                    (int)lround(g * 255.0),
                                    (int)lround(b * 255.0)];
}

+ (NSColor *)colorFromHexString:(NSString *)hexString {
  if (!hexString || hexString.length == 0) {
    return [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19 alpha:1.0];
  }
  NSString *clean = [hexString stringByReplacingOccurrencesOfString:@"#"
                                                         withString:@""];
  NSScanner *scanner = [NSScanner scannerWithString:clean];
  unsigned int hexVal = 0;
  if (![scanner scanHexInt:&hexVal]) {
    return [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19 alpha:1.0];
  }
  if (clean.length == 6) {
    CGFloat r = ((hexVal >> 16) & 0xFF) / 255.0;
    CGFloat g = ((hexVal >> 8) & 0xFF) / 255.0;
    CGFloat b = (hexVal & 0xFF) / 255.0;
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1.0];
  } else if (clean.length == 8) {
    CGFloat r = ((hexVal >> 24) & 0xFF) / 255.0;
    CGFloat g = ((hexVal >> 16) & 0xFF) / 255.0;
    CGFloat b = ((hexVal >> 8) & 0xFF) / 255.0;
    CGFloat a = (hexVal & 0xFF) / 255.0;
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
  }
  return [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19 alpha:1.0];
}

- (instancetype)init {
  self = [super init];
  if (self) {
    [self loadPreferences];
  }
  return self;
}

- (void)loadPreferences {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *savedDir = [defaults stringForKey:kPrefSaveDirectoryKey];
  if (savedDir && savedDir.length > 0) {
    _saveDirectory = [savedDir copy];
  } else {
    _saveDirectory = [[PreferencesManager defaultSaveDirectory] copy];
  }

  double drawThick = [defaults doubleForKey:kPrefDrawThicknessKey];
  _drawThickness =
      (drawThick >= 1.0 && drawThick <= 30.0) ? (CGFloat)drawThick : 4.0;
  NSString *drawColorHex = [defaults stringForKey:kPrefDrawColorKey];
  _drawColor = drawColorHex
                   ? [PreferencesManager colorFromHexString:drawColorHex]
                   : [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19
                                         alpha:1.0];

  double rectThick = [defaults doubleForKey:kPrefRectThicknessKey];
  _rectThickness =
      (rectThick >= 1.0 && rectThick <= 30.0) ? (CGFloat)rectThick : 4.0;
  NSString *rectColorHex = [defaults stringForKey:kPrefRectColorKey];
  _rectColor = rectColorHex
                   ? [PreferencesManager colorFromHexString:rectColorHex]
                   : [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19
                                         alpha:1.0];

  double arrowThick = [defaults doubleForKey:kPrefArrowThicknessKey];
  _arrowThickness =
      (arrowThick >= 1.0 && arrowThick <= 30.0) ? (CGFloat)arrowThick : 4.0;
  NSString *arrowColorHex = [defaults stringForKey:kPrefArrowColorKey];
  _arrowColor = arrowColorHex
                    ? [PreferencesManager colorFromHexString:arrowColorHex]
                    : [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19
                                          alpha:1.0];

  double textFontSz = [defaults doubleForKey:kPrefTextFontSizeKey];
  _textFontSize =
      (textFontSz >= 12.0 && textFontSz <= 72.0) ? (CGFloat)textFontSz : 22.0;
  NSString *textColorHex = [defaults stringForKey:kPrefTextColorKey];
  _textColor = textColorHex
                   ? [PreferencesManager colorFromHexString:textColorHex]
                   : [NSColor colorWithSRGBRed:1.00 green:0.23 blue:0.19
                                         alpha:1.0];
}

- (void)savePreferences {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject:_saveDirectory forKey:kPrefSaveDirectoryKey];
  [defaults setDouble:_drawThickness forKey:kPrefDrawThicknessKey];
  [defaults setObject:[PreferencesManager hexStringFromColor:_drawColor]
               forKey:kPrefDrawColorKey];
  [defaults setDouble:_rectThickness forKey:kPrefRectThicknessKey];
  [defaults setObject:[PreferencesManager hexStringFromColor:_rectColor]
               forKey:kPrefRectColorKey];
  [defaults setDouble:_arrowThickness forKey:kPrefArrowThicknessKey];
  [defaults setObject:[PreferencesManager hexStringFromColor:_arrowColor]
               forKey:kPrefArrowColorKey];
  [defaults setDouble:_textFontSize forKey:kPrefTextFontSizeKey];
  [defaults setObject:[PreferencesManager hexStringFromColor:_textColor]
               forKey:kPrefTextColorKey];
  [defaults synchronize];
}

- (void)setSaveDirectory:(NSString *)saveDirectory {
  _saveDirectory = [saveDirectory copy];
  [self savePreferences];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:kSnipSaveDirectoryChangedNotification
                    object:nil];
}

- (void)setDrawThickness:(CGFloat)drawThickness {
  _drawThickness = fmax(1.0, fmin(drawThickness, 30.0));
  [self savePreferences];
}

- (void)setDrawColor:(NSColor *)drawColor {
  _drawColor = drawColor;
  [self savePreferences];
}

- (void)setRectThickness:(CGFloat)rectThickness {
  _rectThickness = fmax(1.0, fmin(rectThickness, 30.0));
  [self savePreferences];
}

- (void)setRectColor:(NSColor *)rectColor {
  _rectColor = rectColor;
  [self savePreferences];
}

- (void)setArrowThickness:(CGFloat)arrowThickness {
  _arrowThickness = fmax(1.0, fmin(arrowThickness, 30.0));
  [self savePreferences];
}

- (void)setArrowColor:(NSColor *)arrowColor {
  _arrowColor = arrowColor;
  [self savePreferences];
}

- (void)setTextFontSize:(CGFloat)textFontSize {
  _textFontSize = fmax(12.0, fmin(textFontSize, 72.0));
  [self savePreferences];
}

- (void)setTextColor:(NSColor *)textColor {
  _textColor = textColor;
  [self savePreferences];
}

- (void)resetSaveDirectoryToDefault {
  self.saveDirectory = [PreferencesManager defaultSaveDirectory];
}

- (NSString *)resolvedSaveDirectory {
  if (gSaveDirOverride && gSaveDirOverride.length > 0) {
    return [gSaveDirOverride stringByExpandingTildeInPath];
  }
  if (_saveDirectory && _saveDirectory.length > 0) {
    return [_saveDirectory stringByExpandingTildeInPath];
  }
  return
      [[PreferencesManager defaultSaveDirectory] stringByExpandingTildeInPath];
}

- (NSString *)displaySaveDirectory {
  NSString *dir = self.resolvedSaveDirectory;
  NSString *home = NSHomeDirectory();
  if ([dir hasPrefix:home]) {
    return [@"~" stringByAppendingString:[dir substringFromIndex:home.length]];
  }
  return dir;
}

- (BOOL)isStartAtLoginEnabled {
  if (@available(macOS 13.0, *)) {
    SMAppServiceStatus status = [SMAppService mainAppService].status;
    return (status == SMAppServiceStatusEnabled);
  }
  return NO;
}

- (BOOL)setStartAtLogin:(BOOL)enabled error:(NSError **)outError {
  if (@available(macOS 13.0, *)) {
    SMAppService *service = [SMAppService mainAppService];
    if (enabled) {
      if (service.status == SMAppServiceStatusEnabled) {
        return YES;
      }
      return [service registerAndReturnError:outError];
    } else {
      if (service.status == SMAppServiceStatusNotRegistered) {
        return YES;
      }
      return [service unregisterAndReturnError:outError];
    }
  }
  if (outError) {
    *outError = [NSError errorWithDomain:@"com.jacob.snip" code:-1 userInfo:@{
      NSLocalizedDescriptionKey :
          @"Start at login requires macOS 13.0 or later."
    }];
  }
  return NO;
}

@end

@interface ShortcutRecorderControl : NSView {
  BOOL _isRecording;
}
@property(nonatomic, assign) BOOL isRecording;
@end

@implementation ShortcutRecorderControl

- (instancetype)initWithFrame:(NSRect)frameRect {
  self = [super initWithFrame:frameRect];
  if (self) {
    _isRecording = NO;
  }
  return self;
}

- (void)dealloc {
  if (_isRecording) {
    _isRecording = NO;
    [[HotkeyManager sharedManager] registerGlobalHotKey];
  }
}

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (BOOL)canBecomeKeyView {
  return YES;
}

- (BOOL)becomeFirstResponder {
  [self setNeedsDisplay:YES];
  return YES;
}

- (BOOL)resignFirstResponder {
  if (_isRecording) {
    self.isRecording = NO;
  }
  return YES;
}

- (void)setIsRecording:(BOOL)isRecording {
  if (_isRecording == isRecording) {
    return;
  }
  _isRecording = isRecording;
  if (_isRecording) {
    [[HotkeyManager sharedManager] unregisterGlobalHotKey];
  } else {
    [[HotkeyManager sharedManager] registerGlobalHotKey];
  }
  [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
  (void)event;
  [self.window makeFirstResponder:self];
  self.isRecording = !self.isRecording;
}

- (BOOL)performKeyEquivalent:(NSEvent *)event {
  if (_isRecording) {
    [self keyDown:event];
    return YES;
  }
  return [super performKeyEquivalent:event];
}

- (void)keyDown:(NSEvent *)event {
  if (!_isRecording) {
    [super keyDown:event];
    return;
  }

  // Escape key cancels recording
  if (event.keyCode == 53) {
    self.isRecording = NO;
    return;
  }

  NSEventModifierFlags mods =
      event.modifierFlags &
      (NSEventModifierFlagCommand | NSEventModifierFlagShift |
       NSEventModifierFlagOption | NSEventModifierFlagControl);

  BOOL isFunctionKey = (event.keyCode >= kVK_F1 && event.keyCode <= kVK_F12);
  if (mods == 0 && !isFunctionKey) {
    NSBeep();
    return;
  }

  self.isRecording = NO;
  [[HotkeyManager sharedManager] updateShortcutWithKeyCode:event.keyCode
                                                 modifiers:mods];

  [[NSNotificationCenter defaultCenter]
      postNotificationName:kSnipHotkeyChangedNotification
                    object:nil];
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  NSRect bounds = self.bounds;
  NSBezierPath *bgPath =
      [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 1.0, 1.0)
                                      xRadius:6.0
                                      yRadius:6.0];

  if (_isRecording) {
    [[NSColor colorWithCalibratedRed:0.2 green:0.5 blue:0.95
                               alpha:0.15] setFill];
    [bgPath fill];

    [[NSColor systemBlueColor] setStroke];
    [bgPath setLineWidth:2.0];
    [bgPath stroke];

    NSString *recText = @"Press shortcut keys... (ESC to cancel)";
    NSMutableParagraphStyle *style =
        [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    style.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
      NSFontAttributeName : [NSFont systemFontOfSize:12.0
                                              weight:NSFontWeightMedium],
      NSForegroundColorAttributeName : [NSColor systemBlueColor],
      NSParagraphStyleAttributeName : style
    };
    NSSize textSize = [recText sizeWithAttributes:attrs];
    NSRect textRect = NSMakeRect(
        bounds.origin.x,
        bounds.origin.y + (bounds.size.height - textSize.height) / 2.0,
        bounds.size.width, textSize.height);
    [recText drawInRect:textRect withAttributes:attrs];
  } else {
    [[NSColor controlBackgroundColor] setFill];
    [bgPath fill];

    [[NSColor separatorColor] setStroke];
    [bgPath setLineWidth:1.0];
    [bgPath stroke];

    NSString *shortcutText = [HotkeyManager sharedManager].displayString;
    if (shortcutText.length == 0) {
      shortcutText = @"Click to record shortcut";
    }

    NSMutableParagraphStyle *style =
        [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    style.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
      NSFontAttributeName : [NSFont systemFontOfSize:14.0
                                              weight:NSFontWeightSemibold],
      NSForegroundColorAttributeName : [NSColor labelColor],
      NSParagraphStyleAttributeName : style
    };
    NSSize textSize = [shortcutText sizeWithAttributes:attrs];
    NSRect textRect = NSMakeRect(
        bounds.origin.x,
        bounds.origin.y + (bounds.size.height - textSize.height) / 2.0,
        bounds.size.width, textSize.height);
    [shortcutText drawInRect:textRect withAttributes:attrs];
  }
}

@end

@interface PreferencesWindowController () <NSWindowDelegate> {
  ShortcutRecorderControl *_recorderControl;
  NSTextField *_pathField;
  NSButton *_startAtLoginCheckbox;
}
@end

@implementation PreferencesWindowController

+ (instancetype)sharedController {
  static PreferencesWindowController *instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken,
                ^{ instance = [[PreferencesWindowController alloc] init]; });
  return instance;
}

- (instancetype)init {
  NSRect frame = NSMakeRect(0, 0, 460, 340);
  NSWindow *window = [[NSWindow alloc]
      initWithContentRect:frame
                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                  backing:NSBackingStoreBuffered
                    defer:NO];
  [window setTitle:@"Snip Preferences"];
  [window center];
  [window setReleasedWhenClosed:NO];

  self = [super initWithWindow:window];
  if (self) {
    [window setDelegate:self];
    [self setupUI];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(updateUI)
               name:kSnipSaveDirectoryChangedNotification
             object:nil];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(updateUI)
               name:kSnipHotkeyChangedNotification
             object:nil];
  }
  return self;
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setupUI {
  NSView *contentView = self.window.contentView;

  // 1. Shortcut Section
  NSTextField *shortcutTitleLabel =
      [NSTextField labelWithString:@"Global Capture Shortcut"];
  shortcutTitleLabel.font = [NSFont systemFontOfSize:13
                                              weight:NSFontWeightBold];
  shortcutTitleLabel.frame = NSMakeRect(24, 296, 412, 20);
  [contentView addSubview:shortcutTitleLabel];

  NSTextField *shortcutDescLabel = [NSTextField
      labelWithString:@"Click the box below and press your desired shortcut:"];
  shortcutDescLabel.font = [NSFont systemFontOfSize:11
                                             weight:NSFontWeightRegular];
  shortcutDescLabel.textColor = [NSColor secondaryLabelColor];
  shortcutDescLabel.frame = NSMakeRect(24, 276, 412, 16);
  [contentView addSubview:shortcutDescLabel];

  _recorderControl = [[ShortcutRecorderControl alloc]
      initWithFrame:NSMakeRect(24, 232, 250, 36)];
  [contentView addSubview:_recorderControl];

  NSButton *resetShortcutBtn =
      [NSButton buttonWithTitle:@"Reset Shortcut" target:self
                         action:@selector(resetShortcut:)];
  resetShortcutBtn.bezelStyle = NSBezelStyleRounded;
  resetShortcutBtn.frame = NSMakeRect(284, 234, 150, 30);
  [contentView addSubview:resetShortcutBtn];

  // Separator 1
  NSBox *separator1 = [[NSBox alloc] initWithFrame:NSMakeRect(24, 214, 412, 1)];
  separator1.boxType = NSBoxSeparator;
  [contentView addSubview:separator1];

  // 2. Save Location Section
  NSTextField *saveTitleLabel =
      [NSTextField labelWithString:@"Default Save Location"];
  saveTitleLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightBold];
  saveTitleLabel.frame = NSMakeRect(24, 182, 412, 20);
  [contentView addSubview:saveTitleLabel];

  _pathField =
      [NSTextField textFieldWithString:[PreferencesManager sharedManager]
                                           .displaySaveDirectory];
  _pathField.editable = NO;
  _pathField.selectable = YES;
  _pathField.font = [NSFont systemFontOfSize:12];
  _pathField.frame = NSMakeRect(24, 148, 310, 26);
  _pathField.lineBreakMode = NSLineBreakByTruncatingMiddle;
  [contentView addSubview:_pathField];

  NSButton *chooseBtn = [NSButton buttonWithTitle:@"Choose..." target:self
                                           action:@selector(chooseDirectory:)];
  chooseBtn.bezelStyle = NSBezelStyleRounded;
  chooseBtn.frame = NSMakeRect(340, 146, 94, 30);
  [contentView addSubview:chooseBtn];

  NSTextField *saveFootnote = [NSTextField
      labelWithString:@"Screenshots will be saved here automatically when "
                      @"saved."];
  saveFootnote.font = [NSFont systemFontOfSize:11 weight:NSFontWeightRegular];
  saveFootnote.textColor = [NSColor tertiaryLabelColor];
  saveFootnote.frame = NSMakeRect(24, 124, 412, 18);
  [contentView addSubview:saveFootnote];

  // Separator 2
  NSBox *separator2 = [[NSBox alloc] initWithFrame:NSMakeRect(24, 106, 412, 1)];
  separator2.boxType = NSBoxSeparator;
  [contentView addSubview:separator2];

  // 3. General / Startup Section
  NSTextField *generalTitleLabel = [NSTextField labelWithString:@"General"];
  generalTitleLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightBold];
  generalTitleLabel.frame = NSMakeRect(24, 74, 412, 20);
  [contentView addSubview:generalTitleLabel];

  _startAtLoginCheckbox =
      [NSButton checkboxWithTitle:@"Launch Snip at login" target:self
                           action:@selector(toggleStartAtLogin:)];
  _startAtLoginCheckbox.frame = NSMakeRect(24, 46, 412, 22);
  _startAtLoginCheckbox.state =
      [[PreferencesManager sharedManager] isStartAtLoginEnabled]
          ? NSControlStateValueOn
          : NSControlStateValueOff;
  [contentView addSubview:_startAtLoginCheckbox];

  NSTextField *loginFootnote = [NSTextField
      labelWithString:
          @"Automatically start Snip in the menu bar when you log in."];
  loginFootnote.font = [NSFont systemFontOfSize:11 weight:NSFontWeightRegular];
  loginFootnote.textColor = [NSColor tertiaryLabelColor];
  loginFootnote.frame = NSMakeRect(24, 22, 412, 18);
  [contentView addSubview:loginFootnote];
}

- (void)toggleStartAtLogin:(id)sender {
  NSButton *checkbox = (NSButton *)sender;
  BOOL enable = (checkbox.state == NSControlStateValueOn);
  NSError *error = nil;
  BOOL success = [[PreferencesManager sharedManager] setStartAtLogin:enable
                                                               error:&error];
  if (!success) {
    checkbox.state = [[PreferencesManager sharedManager] isStartAtLoginEnabled]
                         ? NSControlStateValueOn
                         : NSControlStateValueOff;
    if (error) {
      NSAlert *alert = [[NSAlert alloc] init];
      alert.messageText = @"Failed to update Login Items";
      alert.informativeText = error.localizedDescription;
      [alert addButtonWithTitle:@"OK"];
      [alert beginSheetModalForWindow:self.window completionHandler:nil];
    }
  }
}

- (void)resetShortcut:(id)sender {
  (void)sender;
  _recorderControl.isRecording = NO;
  [[HotkeyManager sharedManager] resetToDefault];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:kSnipHotkeyChangedNotification
                    object:nil];
  [_recorderControl setNeedsDisplay:YES];
}

- (void)chooseDirectory:(id)sender {
  (void)sender;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  panel.canChooseFiles = NO;
  panel.canChooseDirectories = YES;
  panel.allowsMultipleSelection = NO;
  panel.canCreateDirectories = YES;
  panel.prompt = @"Select Folder";
  panel.message = @"Choose default save folder for screenshots:";
  panel.directoryURL = [NSURL
      fileURLWithPath:[PreferencesManager sharedManager].resolvedSaveDirectory];

  [panel beginSheetModalForWindow:self.window
                completionHandler:^(NSModalResponse result) {
                  if (result == NSModalResponseOK && panel.URL != nil) {
                    NSString *selectedPath = panel.URL.path;
                    [PreferencesManager sharedManager].saveDirectory =
                        selectedPath;
                  }
                }];
}

- (void)updateUI {
  _pathField.stringValue =
      [PreferencesManager sharedManager].displaySaveDirectory;
  _startAtLoginCheckbox.state =
      [[PreferencesManager sharedManager] isStartAtLoginEnabled]
          ? NSControlStateValueOn
          : NSControlStateValueOff;
  [_recorderControl setNeedsDisplay:YES];
}

- (void)showPreferences {
  [self updateUI];
  [NSApp activateIgnoringOtherApps:YES];
  [self.window center];
  [self.window makeKeyAndOrderFront:nil];
}

- (void)windowWillClose:(NSNotification *)notification {
  (void)notification;
  _recorderControl.isRecording = NO;
}

@end
