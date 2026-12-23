// 偽の入力欄にキーを送り、IME と同じ道筋 (NSEvent → Session → 入力欄) で確定した文と入力中の文字を確かめる。
//   SHUNTI_DATA_DIR=<辞書とモデル> SHUNTI_USER_DIR=<作業用> session_test [候補の窓の絵を書くフォルダ]
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>

#include <cstdio>
#include <cstdlib>
#include <filesystem>

#include "../src/cand_panel.h"
#include "../src/core.h"
#include "../src/session.h"

using namespace shunti::mac;

// 入力欄の代わり。Session が使うものだけを持つ
@interface FakeClient : NSObject
@property(nonatomic) NSMutableString* text;   // 確定した文
@property(nonatomic) NSAttributedString* marked;
@property(nonatomic) NSRange markedSelection;
@property(nonatomic) NSString* mode;
@property(nonatomic) NSRect line;
@end

@implementation FakeClient
- (instancetype)init {
    if ((self = [super init])) {
        _text = [NSMutableString string];
        _marked = [[NSAttributedString alloc] init];
        _line = NSMakeRect(200, 500, 1, 20);
    }
    return self;
}
- (void)insertText:(id)s replacementRange:(NSRange)r {
    [_text appendString:[s isKindOfClass:NSAttributedString.class] ? [s string] : s];
    _marked = [[NSAttributedString alloc] init];
}
- (void)setMarkedText:(id)s selectionRange:(NSRange)sel replacementRange:(NSRange)r {
    _marked = [s isKindOfClass:NSAttributedString.class] ? s : [[NSAttributedString alloc] initWithString:s];
    _markedSelection = sel;
}
- (NSRange)selectedRange { return NSMakeRange(_text.length, 0); }
- (NSAttributedString*)attributedSubstringFromRange:(NSRange)r {
    if (NSMaxRange(r) > _text.length) return nil;
    return [[NSAttributedString alloc] initWithString:[_text substringWithRange:r]];
}
- (NSDictionary*)attributesForCharacterIndex:(NSUInteger)i lineHeightRectangle:(NSRect*)r {
    *r = _line;
    return @{};
}
- (CGWindowLevel)windowLevel { return NSNormalWindowLevel; }
- (void)selectInputMode:(NSString*)m { _mode = m; }
@end

static int failures = 0;
static void check(const char* name, bool ok, NSString* got = @"") {
    printf("%s %s%s%s\n", ok ? "ok  " : "FAIL", name, got.length ? ": " : "", got.UTF8String);
    if (!ok) failures++;
}
static void same(const char* name, NSString* got, NSString* want) {
    const bool ok = [got isEqualToString:want];
    check(name, ok, ok ? got : [NSString stringWithFormat:@"got [%@] want [%@]", got, want]);
}

struct Driver {
    Session s;
    FakeClient* c = [[FakeClient alloc] init];
    Client client() { return (Client)(id)c; }
    bool press(unsigned short code, NSString* ch, NSEventModifierFlags f = 0, NSString* plain = nil) {
        NSEvent* e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f timestamp:0 windowNumber:0
                                       context:nil characters:ch charactersIgnoringModifiers:plain ?: ch isARepeat:NO keyCode:code];
        return s.key(e, client());
    }
    void type(const char* t) {
        for (; *t; t++) press(*t == ' ' ? kVK_Space : 0x7F, [NSString stringWithFormat:@"%c", *t]);   // 0x7F = 使われていない物理キー
    }
    bool enter() { return press(kVK_Return, @"\r"); }
    NSString* take() {
        NSString* t = [c.text copy];
        c.text = [NSMutableString string];
        return t;
    }
};

static void snapshot(const char* dir, NSString* name, NSAppearanceName look) {
    NSView* v = CandPanel::shared().view();
    v.appearance = [NSAppearance appearanceNamed:look];
    NSBitmapImageRep* rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    v.appearance = nil;
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[NSString stringWithFormat:@"%s/%@.png", dir, name] atomically:YES];
}

int main(int argc, const char* argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (!getenv("SHUNTI_USER_DIR") || !core().conv.ok()) {
            fprintf(stderr, "SHUNTI_USER_DIR と SHUNTI_DATA_DIR (辞書とモデル) を決めてください\n");
            return 2;
        }
        // 前の試験の学習を引き継がない
        core().learning.clear();
        auto& panel = CandPanel::shared();

        {
            Driver d;
            d.type("kyouhaiitenkidesune");
            same("marked", d.c.marked.string, @"きょうはいいてんきですね");
            check("marked underline", [d.c.marked attribute:NSUnderlineStyleAttributeName atIndex:0 effectiveRange:nil] != nil);
            check("caret at end", d.c.markedSelection.location == d.c.marked.length);
            check("live panel", panel.visible());
            if (argc > 1) snapshot(argv[1], @"live", NSAppearanceNameAqua);
            d.type(" ");
            same("converted", d.c.marked.string, @"今日はいい天気ですね");
            if (argc > 1) {
                snapshot(argv[1], @"convert_light", NSAppearanceNameAqua);
                snapshot(argv[1], @"convert_dark", NSAppearanceNameDarkAqua);
            }
            check("enter eaten", d.enter());
            same("commit", d.take(), @"今日はいい天気ですね");
            check("marked cleared", d.c.marked.length == 0);
            check("enter passes when idle", !d.enter());
        }
        {
            Driver d;
            d.type("nihongo");
            check("cmd passes", !d.press(kVK_ANSI_S, @"s", NSEventModifierFlagCommand));
            same("cmd commits", d.take(), @"にほんご");
            d.type("katakana");
            d.press(kVK_ANSI_K, @"\v", NSEventModifierFlagControl, @"k");
            d.enter();
            same("ctrl+k", d.take(), @"カタカナ");
            d.type("abc");
            d.press(kVK_Escape, @"\x1b");
            d.press(kVK_Escape, @"\x1b");
            check("esc clears", d.c.marked.length == 0 && d.take().length == 0);
            check("backspace passes when idle", !d.press(kVK_Delete, @"\x7f"));
        }
        {
            Driver d;   // 英数・かな
            d.type("kana");
            check("eisu eaten", d.press(kVK_JIS_Eisu, @""));
            same("eisu commits", d.take(), @"かな");
            same("eisu mode", d.c.mode, @"com.apple.inputmethod.Roman");
            check("roman passes", !d.press(0x7F, @"a"));
            Driver e;
            check("new field keeps roman", !e.s.japanese());
            d.press(kVK_JIS_Kana, @"");
            same("kana mode", d.c.mode, @"com.apple.inputmethod.Japanese");
            check("japanese eats", d.press(0x7F, @"a"));
            d.s.finish(d.client());
            same("finish commits", d.take(), @"あ");
            check("finish hides panel", !panel.visible());
        }
        {
            Driver d;   // 候補を選ぶ・マウスで選ぶ
            d.type("kikai ");
            NSString* first = d.c.marked.string;
            d.type(" ");
            check("space next", ![d.c.marked.string isEqualToString:first], d.c.marked.string);
            NSView* v = panel.view();
            // 1 行目の真ん中をクリック (view は上が原点)
            const NSPoint p = [v convertPoint:NSMakePoint(NSMidX(v.bounds), 14) toView:nil];
            [v mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0 timestamp:0
                                       windowNumber:v.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:0]];
            d.enter();
            same("click selects first", d.take(), first);
        }
        {
            Driver d;   // 画面の下の端では、候補の窓を字の上に出す
            const NSRect area = NSScreen.mainScreen.visibleFrame;
            d.c.line = NSMakeRect(NSMinX(area) + 50, NSMinY(area) + 5, 1, 20);
            d.type("kikai ");
            const NSRect f = panel.view().window.frame;
            check("panel above at bottom", NSMinY(f) >= NSMaxY(d.c.line));
            d.enter();
        }
        printf(failures ? "%d FAILED\n" : "all ok\n", failures);
    }
    return failures ? 1 : 0;
}
