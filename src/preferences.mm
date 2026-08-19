#import "preferences.hh"
#import "hotkey_manager.hh"

NSString *const kSnipHotkeyChangedNotification =
    @"SnipHotkeyChangedNotification";
NSString *const kSnipSaveDirectoryChangedNotification =
    @"SnipSaveDirectoryChangedNotification";

static NSString *const kPrefSaveDirectoryKey = @"snip_save_directory";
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
}

- (void)savePreferences {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject:_saveDirectory forKey:kPrefSaveDirectoryKey];
  [defaults synchronize];
}

- (void)setSaveDirectory:(NSString *)saveDirectory {
  _saveDirectory = [saveDirectory copy];
  [self savePreferences];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:kSnipSaveDirectoryChangedNotification
                    object:nil];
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
  NSRect frame = NSMakeRect(0, 0, 460, 270);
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
  shortcutTitleLabel.frame = NSMakeRect(24, 226, 412, 20);
  [contentView addSubview:shortcutTitleLabel];

  NSTextField *shortcutDescLabel = [NSTextField
      labelWithString:@"Click the box below and press your desired shortcut:"];
  shortcutDescLabel.font = [NSFont systemFontOfSize:11
                                             weight:NSFontWeightRegular];
  shortcutDescLabel.textColor = [NSColor secondaryLabelColor];
  shortcutDescLabel.frame = NSMakeRect(24, 206, 412, 16);
  [contentView addSubview:shortcutDescLabel];

  _recorderControl = [[ShortcutRecorderControl alloc]
      initWithFrame:NSMakeRect(24, 162, 250, 36)];
  [contentView addSubview:_recorderControl];

  NSButton *resetShortcutBtn =
      [NSButton buttonWithTitle:@"Reset Shortcut" target:self
                         action:@selector(resetShortcut:)];
  resetShortcutBtn.bezelStyle = NSBezelStyleRounded;
  resetShortcutBtn.frame = NSMakeRect(284, 164, 150, 30);
  [contentView addSubview:resetShortcutBtn];

  // Separator
  NSBox *separator = [[NSBox alloc] initWithFrame:NSMakeRect(24, 142, 412, 1)];
  separator.boxType = NSBoxSeparator;
  [contentView addSubview:separator];

  // 2. Save Location Section
  NSTextField *saveTitleLabel =
      [NSTextField labelWithString:@"Default Save Location"];
  saveTitleLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightBold];
  saveTitleLabel.frame = NSMakeRect(24, 110, 412, 20);
  [contentView addSubview:saveTitleLabel];

  _pathField =
      [NSTextField textFieldWithString:[PreferencesManager sharedManager]
                                           .displaySaveDirectory];
  _pathField.editable = NO;
  _pathField.selectable = YES;
  _pathField.font = [NSFont systemFontOfSize:12];
  _pathField.frame = NSMakeRect(24, 76, 310, 26);
  _pathField.lineBreakMode = NSLineBreakByTruncatingMiddle;
  [contentView addSubview:_pathField];

  NSButton *chooseBtn = [NSButton buttonWithTitle:@"Choose..." target:self
                                           action:@selector(chooseDirectory:)];
  chooseBtn.bezelStyle = NSBezelStyleRounded;
  chooseBtn.frame = NSMakeRect(340, 74, 94, 30);
  [contentView addSubview:chooseBtn];

  NSTextField *saveFootnote = [NSTextField
      labelWithString:@"Screenshots will be saved here automatically when "
                      @"saved."];
  saveFootnote.font = [NSFont systemFontOfSize:11 weight:NSFontWeightRegular];
  saveFootnote.textColor = [NSColor tertiaryLabelColor];
  saveFootnote.frame = NSMakeRect(24, 48, 412, 18);
  [contentView addSubview:saveFootnote];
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
