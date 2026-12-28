// shunti IME の設定 (ShuntiIME.app の中の ShuntiSettings.app)。入力メニューから開く。
#import <Cocoa/Cocoa.h>

#include "settings_window.h"

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation AppDelegate {
    ShuntiSettingsController* controller_;
}

- (void)applicationDidFinishLaunching:(NSNotification*)n {
    controller_ = [[ShuntiSettingsController alloc] init];
    [controller_.window center];
    [controller_.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)app { return YES; }

@end

static NSMenu* main_menu() {
    NSMenu* bar = [[NSMenu alloc] init];
    NSMenu* app = [[NSMenu alloc] init];
    [app addItemWithTitle:@"shunti IME の設定を終了" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu* edit = [[NSMenu alloc] initWithTitle:@"編集"];
    [edit addItemWithTitle:@"取り消す" action:@selector(undo:) keyEquivalent:@"z"];
    [edit addItemWithTitle:@"カット" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"コピー" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"ペースト" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"すべてを選択" action:@selector(selectAll:) keyEquivalent:@"a"];
    [edit addItemWithTitle:@"閉じる" action:@selector(performClose:) keyEquivalent:@"w"];
    for (NSMenu* m in @[ app, edit ]) {
        NSMenuItem* i = [[NSMenuItem alloc] init];
        i.submenu = m;
        [bar addItem:i];
    }
    return bar;
}

int main() {
    @autoreleasepool {
        NSApplication* app = NSApplication.sharedApplication;
        static AppDelegate* d;
        d = [[AppDelegate alloc] init];
        app.delegate = d;
        app.mainMenu = main_menu();
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
    }
    return 0;
}
