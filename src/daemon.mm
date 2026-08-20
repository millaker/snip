#import "daemon.hh"
#import <Cocoa/Cocoa.h>
#import <errno.h>
#import <fcntl.h>
#include <fmt/core.h>
#import <sys/file.h>
#import <unistd.h>

#import "annotation_engine.hh"
#import "hotkey_manager.hh"
#import "preferences.hh"
#import "snip_view.hh"

static int gLockFd = -1;

static BOOL AcquireSingleInstanceLock() {
  gLockFd = open("/tmp/snip_daemon.lock", O_RDWR | O_CREAT, 0666);
  if (gLockFd < 0) {
    return YES;
  }
  if (flock(gLockFd, LOCK_EX | LOCK_NB) != 0) {
    if (errno == EWOULDBLOCK || errno == EAGAIN) {
      return NO;
    }
  }
  return YES;
}

@interface DaemonController : NSObject <NSApplicationDelegate> {
  NSStatusItem *_statusItem;
  NSMenu *_statusMenu;
  NSMenuItem *_captureMenuItem;
  BOOL _isCapturing;
}
@property(nonatomic, strong) PreferencesWindowController *preferencesController;

+ (DaemonController *)sharedController;
- (void)triggerCapture:(id)sender;
- (void)openPreferences:(id)sender;
- (void)quitApp:(id)sender;
- (void)updateHotkeyUI;
@end

@implementation DaemonController

+ (DaemonController *)sharedController {
  static DaemonController *instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{ instance = [[DaemonController alloc] init]; });
  return instance;
}

- (instancetype)init {
  self = [super init];
  if (self) {
    _isCapturing = NO;
    self.preferencesController = [PreferencesWindowController sharedController];
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(updateHotkeyUI)
               name:kSnipHotkeyChangedNotification
             object:nil];
  }
  return self;
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
  (void)notification;
  [self setupStatusItem];
  [self registerHotKey];
}

- (void)setupStatusItem {
  _statusItem = [[NSStatusBar systemStatusBar]
      statusItemWithLength:NSSquareStatusItemLength];

  NSImage *icon = [NSImage imageNamed:@"StatusBarIcon"];
  if (!icon) {
    NSString *iconPath =
        [[NSBundle mainBundle] pathForImageResource:@"StatusBarIcon"];
    if (iconPath) {
      icon = [[NSImage alloc] initWithContentsOfFile:iconPath];
    }
  }

  if (icon) {
    [icon setSize:NSMakeSize(18.0, 18.0)];
    [icon setTemplate:YES];
  } else if (@available(macOS 11.0, *)) {
    icon = [NSImage imageWithSystemSymbolName:@"camera.viewfinder"
                     accessibilityDescription:@"Snip"];
    if (!icon) {
      icon = [NSImage imageWithSystemSymbolName:@"crop"
                       accessibilityDescription:@"Snip"];
    }
    if (icon) {
      [icon setTemplate:YES];
    }
  }

  if (icon) {
    _statusItem.button.image = icon;
    _statusItem.button.imagePosition = NSImageOnly;
  } else {
    _statusItem.button.title = @"✂";
  }

  _statusMenu = [[NSMenu alloc] initWithTitle:@"Snip"];

  _captureMenuItem =
      [[NSMenuItem alloc] initWithTitle:@"Capture Screen"
                                 action:@selector(triggerCapture:)
                          keyEquivalent:@""];
  _captureMenuItem.target = self;
  [_statusMenu addItem:_captureMenuItem];

  NSMenuItem *prefItem =
      [[NSMenuItem alloc] initWithTitle:@"Preferences..."
                                 action:@selector(openPreferences:)
                          keyEquivalent:@","];
  prefItem.target = self;
  [_statusMenu addItem:prefItem];

  [_statusMenu addItem:[NSMenuItem separatorItem]];

  NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit Snip"
                                                    action:@selector(quitApp:)
                                             keyEquivalent:@"q"];
  quitItem.target = self;
  [_statusMenu addItem:quitItem];

  _statusItem.menu = _statusMenu;

  [self updateHotkeyUI];
}

- (void)updateHotkeyUI {
  NSString *shortcut = [HotkeyManager sharedManager].displayString;
  if (shortcut.length > 0) {
    _captureMenuItem.title =
        [NSString stringWithFormat:@"Capture Screen (%@)", shortcut];
  } else {
    _captureMenuItem.title = @"Capture Screen";
  }
}

- (void)registerHotKey {
  HotkeyManager *manager = [HotkeyManager sharedManager];
  __weak __typeof__(self) weakSelf = self;
  [manager registerGlobalHotKeyWithHandler:^{ [weakSelf triggerCapture:nil]; }];
}

- (void)triggerCapture:(id)sender {
  (void)sender;
  if (_isCapturing) {
    return;
  }
  _isCapturing = YES;

  dispatch_async(dispatch_get_main_queue(), ^{
    CGImageRef cropped = SnipScreen();
    if (!cropped) {
      [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
      self->_isCapturing = NO;
      return;
    }
    // AnnotateImage returns immediately; the session ends in this handler.
    AnnotateImage(cropped, ^{
      CGImageRelease(cropped);
      [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
      self->_isCapturing = NO;
    });
  });
}

- (void)openPreferences:(id)sender {
  (void)sender;
  [self.preferencesController showPreferences];
}

- (void)quitApp:(id)sender {
  (void)sender;
  [NSApp terminate:nil];
}

@end

int RunDaemon() {
  if (!AcquireSingleInstanceLock()) {
    fmt::print("Snip daemon is already running.\n");
    return 0;
  }

  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    DaemonController *controller = [DaemonController sharedController];
    [NSApp setDelegate:controller];

    fmt::print("Snip daemon running in background. Shortcut: {}\n",
               [[HotkeyManager sharedManager].displayString UTF8String]);

    [NSApp run];
  }

  if (gLockFd >= 0) {
    close(gLockFd);
    gLockFd = -1;
  }

  return 0;
}
