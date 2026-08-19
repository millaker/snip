#import "hotkey_manager.hh"
#import <Carbon/Carbon.h>

static NSString *const kPrefKeyCodeKey = @"snip_hotkey_keycode";
static NSString *const kPrefModifiersKey = @"snip_hotkey_modifiers";

static const CGKeyCode kDefaultKeyCode = kVK_ANSI_S;  // 'S'
static const NSEventModifierFlags kDefaultCocoaModifiers =
    NSEventModifierFlagCommand | NSEventModifierFlagShift;

static OSStatus CarbonHotKeyHandler(EventHandlerCallRef nextHandler,
                                    EventRef theEvent, void *userData) {
  (void)nextHandler;
  EventHotKeyID hkID;
  OSStatus status =
      GetEventParameter(theEvent, kEventParamDirectObject, typeEventHotKeyID,
                        NULL, sizeof(hkID), NULL, &hkID);
  if (status == noErr && hkID.signature == 'snip' && hkID.id == 1) {
    HotkeyManager *manager = (__bridge HotkeyManager *)userData;
    if (manager.hotkeyHandler) {
      dispatch_async(dispatch_get_main_queue(), ^{ manager.hotkeyHandler(); });
    }
  }
  return noErr;
}

@implementation HotkeyManager {
  EventHotKeyRef _hotKeyRef;
  EventHandlerRef _eventHandlerRef;
}

+ (instancetype)sharedManager {
  static HotkeyManager *instance = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{ instance = [[HotkeyManager alloc] init]; });
  return instance;
}

- (instancetype)init {
  self = [super init];
  if (self) {
    _hotKeyRef = NULL;
    _eventHandlerRef = NULL;
    [self loadPreferences];
  }
  return self;
}

- (void)dealloc {
  [self unregisterGlobalHotKey];
  if (_eventHandlerRef) {
    RemoveEventHandler(_eventHandlerRef);
    _eventHandlerRef = NULL;
  }
}

- (void)loadPreferences {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([defaults objectForKey:kPrefKeyCodeKey] != nil) {
    _keyCode = (CGKeyCode)[defaults integerForKey:kPrefKeyCodeKey];
    _cocoaModifiers =
        (NSEventModifierFlags)[defaults integerForKey:kPrefModifiersKey];
    _carbonModifiers = [HotkeyManager carbonModifiersFromCocoa:_cocoaModifiers];
  } else {
    [self resetToDefault];
  }
}

- (void)savePreferences {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setInteger:_keyCode forKey:kPrefKeyCodeKey];
  [defaults setInteger:_cocoaModifiers forKey:kPrefModifiersKey];
  [defaults synchronize];
}

- (void)resetToDefault {
  _keyCode = kDefaultKeyCode;
  _cocoaModifiers = kDefaultCocoaModifiers;
  _carbonModifiers = [HotkeyManager carbonModifiersFromCocoa:_cocoaModifiers];
  [self savePreferences];

  if (_hotkeyHandler) {
    [self registerGlobalHotKeyWithHandler:_hotkeyHandler];
  }
}

- (void)updateShortcutWithKeyCode:(CGKeyCode)keyCode
                        modifiers:(NSEventModifierFlags)modifiers {
  _keyCode = keyCode;
  _cocoaModifiers = modifiers;
  _carbonModifiers = [HotkeyManager carbonModifiersFromCocoa:modifiers];
  [self savePreferences];

  if (_hotkeyHandler) {
    [self registerGlobalHotKeyWithHandler:_hotkeyHandler];
  }
}

- (BOOL)registerGlobalHotKey {
  return [self registerGlobalHotKeyWithHandler:_hotkeyHandler];
}

- (BOOL)registerGlobalHotKeyWithHandler:(HotkeyActionBlock)handler {
  if (handler) {
    self.hotkeyHandler = handler;
  }
  if (!self.hotkeyHandler) {
    return NO;
  }

  if (_hotKeyRef) {
    UnregisterEventHotKey(_hotKeyRef);
    _hotKeyRef = NULL;
  }

  if (!_eventHandlerRef) {
    EventTypeSpec eventType;
    eventType.eventClass = kEventClassKeyboard;
    eventType.eventKind = kEventHotKeyPressed;
    OSStatus err = InstallApplicationEventHandler(
        &CarbonHotKeyHandler, 1, &eventType, (__bridge void *)self,
        &_eventHandlerRef);
    if (err != noErr) {
      NSLog(@"[HotkeyManager] Failed to install Carbon event handler: %d",
            (int)err);
      return NO;
    }
  }

  EventHotKeyID hotKeyID;
  hotKeyID.signature = 'snip';
  hotKeyID.id = 1;

  OSStatus err =
      RegisterEventHotKey((UInt32)_keyCode, _carbonModifiers, hotKeyID,
                          GetApplicationEventTarget(), 0, &_hotKeyRef);

  if (err != noErr) {
    NSLog(@"[HotkeyManager] Failed to register global hotkey (code=%d, "
          @"mods=%u): %d",
          (int)_keyCode, (unsigned int)_carbonModifiers, (int)err);
    return NO;
  }

  return YES;
}

- (void)unregisterGlobalHotKey {
  if (_hotKeyRef) {
    UnregisterEventHotKey(_hotKeyRef);
    _hotKeyRef = NULL;
  }
}

- (NSString *)displayString {
  NSString *modStr = [HotkeyManager stringForModifiers:_cocoaModifiers];
  NSString *keyStr = [HotkeyManager stringForKeyCode:_keyCode];
  return [NSString stringWithFormat:@"%@%@", modStr, keyStr];
}

- (NSString *)keyEquivalent {
  NSString *str = [HotkeyManager stringForKeyCode:_keyCode];
  return [str lowercaseString];
}

- (NSEventModifierFlags)keyEquivalentModifierMask {
  return _cocoaModifiers;
}

+ (UInt32)carbonModifiersFromCocoa:(NSEventModifierFlags)flags {
  UInt32 carbonMods = 0;
  if (flags & NSEventModifierFlagCommand) carbonMods |= cmdKey;
  if (flags & NSEventModifierFlagShift) carbonMods |= shiftKey;
  if (flags & NSEventModifierFlagOption) carbonMods |= optionKey;
  if (flags & NSEventModifierFlagControl) carbonMods |= controlKey;
  return carbonMods;
}

+ (NSEventModifierFlags)cocoaModifiersFromCarbon:(UInt32)carbonMods {
  NSEventModifierFlags flags = 0;
  if (carbonMods & cmdKey) flags |= NSEventModifierFlagCommand;
  if (carbonMods & shiftKey) flags |= NSEventModifierFlagShift;
  if (carbonMods & optionKey) flags |= NSEventModifierFlagOption;
  if (carbonMods & controlKey) flags |= NSEventModifierFlagControl;
  return flags;
}

+ (NSString *)stringForModifiers:(NSEventModifierFlags)modifiers {
  NSMutableString *str = [NSMutableString string];
  if (modifiers & NSEventModifierFlagControl) [str appendString:@"⌃"];
  if (modifiers & NSEventModifierFlagOption) [str appendString:@"⌥"];
  if (modifiers & NSEventModifierFlagShift) [str appendString:@"⇧"];
  if (modifiers & NSEventModifierFlagCommand) [str appendString:@"⌘"];
  return str;
}

+ (NSString *)stringForKeyCode:(CGKeyCode)keyCode {
  switch (keyCode) {
    case kVK_ANSI_A:
      return @"A";
    case kVK_ANSI_B:
      return @"B";
    case kVK_ANSI_C:
      return @"C";
    case kVK_ANSI_D:
      return @"D";
    case kVK_ANSI_E:
      return @"E";
    case kVK_ANSI_F:
      return @"F";
    case kVK_ANSI_G:
      return @"G";
    case kVK_ANSI_H:
      return @"H";
    case kVK_ANSI_I:
      return @"I";
    case kVK_ANSI_J:
      return @"J";
    case kVK_ANSI_K:
      return @"K";
    case kVK_ANSI_L:
      return @"L";
    case kVK_ANSI_M:
      return @"M";
    case kVK_ANSI_N:
      return @"N";
    case kVK_ANSI_O:
      return @"O";
    case kVK_ANSI_P:
      return @"P";
    case kVK_ANSI_Q:
      return @"Q";
    case kVK_ANSI_R:
      return @"R";
    case kVK_ANSI_S:
      return @"S";
    case kVK_ANSI_T:
      return @"T";
    case kVK_ANSI_U:
      return @"U";
    case kVK_ANSI_V:
      return @"V";
    case kVK_ANSI_W:
      return @"W";
    case kVK_ANSI_X:
      return @"X";
    case kVK_ANSI_Y:
      return @"Y";
    case kVK_ANSI_Z:
      return @"Z";
    case kVK_ANSI_0:
      return @"0";
    case kVK_ANSI_1:
      return @"1";
    case kVK_ANSI_2:
      return @"2";
    case kVK_ANSI_3:
      return @"3";
    case kVK_ANSI_4:
      return @"4";
    case kVK_ANSI_5:
      return @"5";
    case kVK_ANSI_6:
      return @"6";
    case kVK_ANSI_7:
      return @"7";
    case kVK_ANSI_8:
      return @"8";
    case kVK_ANSI_9:
      return @"9";
    case kVK_ANSI_Equal:
      return @"=";
    case kVK_ANSI_Minus:
      return @"-";
    case kVK_ANSI_RightBracket:
      return @"]";
    case kVK_ANSI_LeftBracket:
      return @"[";
    case kVK_ANSI_Quote:
      return @"'";
    case kVK_ANSI_Semicolon:
      return @";";
    case kVK_ANSI_Backslash:
      return @"\\";
    case kVK_ANSI_Comma:
      return @",";
    case kVK_ANSI_Slash:
      return @"/";
    case kVK_ANSI_Period:
      return @".";
    case kVK_ANSI_Grave:
      return @"`";
    case kVK_Return:
      return @"↩";
    case kVK_Tab:
      return @"⇥";
    case kVK_Space:
      return @"Space";
    case kVK_Delete:
      return @"⌫";
    case kVK_ForwardDelete:
      return @"⌦";
    case kVK_Escape:
      return @"ESC";
    case kVK_LeftArrow:
      return @"←";
    case kVK_RightArrow:
      return @"→";
    case kVK_DownArrow:
      return @"↓";
    case kVK_UpArrow:
      return @"↑";
    case kVK_F1:
      return @"F1";
    case kVK_F2:
      return @"F2";
    case kVK_F3:
      return @"F3";
    case kVK_F4:
      return @"F4";
    case kVK_F5:
      return @"F5";
    case kVK_F6:
      return @"F6";
    case kVK_F7:
      return @"F7";
    case kVK_F8:
      return @"F8";
    case kVK_F9:
      return @"F9";
    case kVK_F10:
      return @"F10";
    case kVK_F11:
      return @"F11";
    case kVK_F12:
      return @"F12";
    default:
      break;
  }

  // Dynamic layout fallback
  TISInputSourceRef currentKeyboard = TISCopyCurrentKeyboardInputSource();
  if (currentKeyboard) {
    CFDataRef layoutData = (CFDataRef)TISGetInputSourceProperty(
        currentKeyboard, kTISPropertyUnicodeKeyLayoutData);
    if (layoutData) {
      const UCKeyboardLayout *keyboardLayout =
          (const UCKeyboardLayout *)CFDataGetBytePtr(layoutData);
      UInt32 deadKeyState = 0;
      UniCharCount actualLength = 0;
      UniChar unicodeString[4];

      OSStatus status =
          UCKeyTranslate(keyboardLayout, keyCode, kUCKeyActionDisplay, 0,
                         LMGetKbdType(), kUCKeyTranslateNoDeadKeysBit,
                         &deadKeyState, 4, &actualLength, unicodeString);
      CFRelease(currentKeyboard);

      if (status == noErr && actualLength > 0) {
        return [[NSString stringWithCharacters:unicodeString
                                        length:actualLength] uppercaseString];
      }
    } else {
      CFRelease(currentKeyboard);
    }
  }

  return [NSString stringWithFormat:@"Key#%d", (int)keyCode];
}

@end
