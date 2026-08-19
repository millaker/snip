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

+ (instancetype)sharedManager;
+ (NSString*)defaultSaveDirectory;

- (void)loadPreferences;
- (void)savePreferences;
- (void)resetSaveDirectoryToDefault;

@end

@interface PreferencesWindowController : NSWindowController

+ (instancetype)sharedController;
- (void)showPreferences;

@end
#endif

/// Sets a runtime save directory override (e.g. from CLI flag)
void SetSaveDirectoryOverride(const std::string& dir);
