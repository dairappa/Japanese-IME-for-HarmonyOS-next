// 設定の窓 (ShuntiSettings.app)。変えるとすぐ settings.json に書き、IME は次に打ち始めたときに読み直す。
#pragma once
#import <Cocoa/Cocoa.h>

@interface ShuntiSettingsController : NSObject <NSWindowDelegate>
@property(nonatomic, readonly) NSWindow* window;
@property(nonatomic, readonly) NSTabView* tabs;
- (instancetype)init;
@end
