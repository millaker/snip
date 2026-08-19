#pragma once
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>

typedef void (^HotkeyActionBlock)(void);

@interface HotkeyManager : NSObject

@property(nonatomic, assign) CGKeyCode keyCode;
@property(nonatomic, assign) NSEventModifierFlags cocoaModifiers;
@property(nonatomic, assign) UInt32 carbonModifiers;
@property(nonatomic, copy) HotkeyActionBlock hotkeyHandler;

@property(nonatomic, readonly) NSString* displayString;
@property(nonatomic, readonly) NSString* keyEquivalent;
@property(nonatomic, readonly) NSEventModifierFlags keyEquivalentModifierMask;

+ (instancetype)sharedManager;

- (void)loadPreferences;
- (void)savePreferences;
- (void)resetToDefault;
- (void)updateShortcutWithKeyCode:(CGKeyCode)keyCode
                        modifiers:(NSEventModifierFlags)modifiers;

- (BOOL)registerGlobalHotKey;
- (BOOL)registerGlobalHotKeyWithHandler:(HotkeyActionBlock)handler;
- (void)unregisterGlobalHotKey;

+ (NSString*)stringForKeyCode:(CGKeyCode)keyCode;
+ (NSString*)stringForModifiers:(NSEventModifierFlags)modifiers;
+ (UInt32)carbonModifiersFromCocoa:(NSEventModifierFlags)flags;
+ (NSEventModifierFlags)cocoaModifiersFromCarbon:(UInt32)carbonMods;

@end
