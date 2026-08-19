#pragma once
#include <string>

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>

extern NSString* const kSnipHotkeyChangedNotification;
extern NSString* const kSnipSaveDirectoryChangedNotification;

@interface PreferencesManager : NSObject

@property(nonatomic, copy) NSString* saveDirectory;
@property(nonatomic, readonly) NSString* resolvedSaveDirectory;
@property(nonatomic, readonly) NSString* displaySaveDirectory;

@property(nonatomic, assign) CGFloat drawThickness;
@property(nonatomic, strong) NSColor* drawColor;

@property(nonatomic, assign) CGFloat rectThickness;
@property(nonatomic, strong) NSColor* rectColor;

@property(nonatomic, assign) CGFloat arrowThickness;
@property(nonatomic, strong) NSColor* arrowColor;

@property(nonatomic, assign) CGFloat textFontSize;
@property(nonatomic, strong) NSColor* textColor;

@property(nonatomic, readonly) BOOL isStartAtLoginEnabled;

+ (instancetype)sharedManager;
+ (NSString*)defaultSaveDirectory;
+ (NSString*)hexStringFromColor:(NSColor*)color;
+ (NSColor*)colorFromHexString:(NSString*)hexString;

- (void)loadPreferences;
- (void)savePreferences;
- (void)resetSaveDirectoryToDefault;
- (BOOL)setStartAtLogin:(BOOL)enabled error:(NSError**)outError;

@end

@interface PreferencesWindowController : NSWindowController

+ (instancetype)sharedController;
- (void)showPreferences;

@end
#endif

/// Sets a runtime save directory override (e.g. from CLI flag)
void SetSaveDirectoryOverride(const std::string& dir);
