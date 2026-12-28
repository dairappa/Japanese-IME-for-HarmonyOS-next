// IMKit とのつなぎ。入力欄ごとに 1 つ作られる。中身は Session。
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
#import <InputMethodKit/InputMethodKit.h>

#include <cstdio>
#include <filesystem>
#include <memory>

#include "core.h"
#include "session.h"

using namespace shunti::mac;

// 調べる用: 設定のフォルダに key_trace.on があるときだけ、キーを押した・離した通知が届いたかを key_trace.txt に書く
// (同時押しのかな配列に要る)。どのキーかは打った文が分かってしまうので書かない
static bool key_trace_on() {
    static const bool on = [] {
        std::error_code ec;
        return std::filesystem::exists(user_dir() / "key_trace.on", ec);
    }();
    return on;
}

static void key_trace(NSEvent* event, NSString* app) {
    FILE* f = fopen((user_dir() / "key_trace.txt").c_str(), "a");
    if (!f) return;
    fprintf(f, "%.3f\t%s\t%s\n", event.timestamp, event.type == NSEventTypeKeyUp ? "up" : event.isARepeat ? "repeat" : "down",
            app.UTF8String ?: "");
    fclose(f);
}

// 「英数 (shunti IME)」が入力ソースに足されていなければ、英字のキー配列 (ABC など) に切り替える
static bool select_ascii_layout() {
    NSString* roman = [NSBundle.mainBundle.bundleIdentifier stringByAppendingString:@".Roman"];
    NSArray* enabled = CFBridgingRelease(
        TISCreateInputSourceList((__bridge CFDictionaryRef) @{(__bridge NSString*)kTISPropertyInputSourceID : roman}, false));
    if (enabled.count > 0) return false;
    TISInputSourceRef s = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    if (!s) return false;
    const OSStatus e = TISSelectInputSource(s);
    CFRelease(s);
    return e == noErr;
}

@interface ShuntiInputController : IMKInputController
@end

@implementation ShuntiInputController {
    std::unique_ptr<Session> session_;
}

- (instancetype)initWithServer:(IMKServer*)server delegate:(id)delegate client:(id)inputClient {
    if ((self = [super initWithServer:server delegate:delegate client:inputClient])) {
        session_ = std::make_unique<Session>();
        session_->to_ascii = select_ascii_layout;
    }
    return self;
}

- (NSUInteger)recognizedEvents:(id)sender {
    // 離した通知は、同時押しのキー配列のときだけ受け取る (届かなくても動く。layout_input.h)
    return NSEventMaskKeyDown | (key_trace_on() || !core().settings.get().layout.empty() ? NSEventMaskKeyUp : 0);
}

- (BOOL)handleEvent:(NSEvent*)event client:(id)sender {
    if (!event || !sender) return NO;   // 絵文字の一覧などから空で呼ばれることがある
    if (key_trace_on() && (event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp)) key_trace(event, [sender bundleIdentifier]);
    return session_->key(event, sender);
}

- (void)activateServer:(id)sender {
    [super activateServer:sender];
    session_->activate();
}

- (void)deactivateServer:(id)sender {
    session_->finish(sender ?: self.client);
    [super deactivateServer:sender];
}

- (void)commitComposition:(id)sender {
    session_->finish(sender ?: self.client);
}

- (void)setValue:(id)value forTag:(long)tag client:(id)sender {
    if (tag == kTextServiceInputModePropertyTag && [value isKindOfClass:NSString.class])
        session_->set_japanese(![value isEqualToString:@"com.apple.inputmethod.Roman"], sender ?: self.client);
    [super setValue:value forTag:tag client:sender];
}

// 入力メニューの項目
- (NSMenu*)menu {
    NSMenu* m = [[NSMenu alloc] initWithTitle:@"shunti IME"];
    [m addItemWithTitle:@"shunti IME の設定・ユーザー辞書…" action:@selector(showPreferences:) keyEquivalent:@""];
    return m;
}

- (void)showPreferences:(id)sender {
    NSURL* app = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Applications/ShuntiSettings.app"];
    NSWorkspaceOpenConfiguration* c = [NSWorkspaceOpenConfiguration configuration];
    c.activates = YES;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:app
                                        configuration:c
                                    completionHandler:^(NSRunningApplication*, NSError* e) {
                                        if (e) NSLog(@"shunti: 設定を開けません: %@", e);
                                    }];
}

- (id)composedString:(id)sender { return session_->composed(); }

- (void)hidePalettes {
    session_->hide_panel();
    [super hidePalettes];
}

@end
