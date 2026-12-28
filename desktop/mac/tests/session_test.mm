// 偽の入力欄にキーを送り、IME と同じ道筋 (NSEvent → Session → 入力欄) で確定した文と入力中の文字を確かめる。
//   SHUNTI_DATA_DIR=<辞書とモデル> SHUNTI_USER_DIR=<作業用> session_test [候補の窓の絵を書くフォルダ]
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <set>

#include "../src/cand_panel.h"
#include "../src/core.h"
#include "../src/session.h"

using namespace shunti::mac;
using shunti::u16;

// 入力欄の代わり。Session が使うものだけを持つ
@interface FakeClient : NSObject
@property(nonatomic) NSMutableString* text;   // 確定した文
@property(nonatomic) NSAttributedString* marked;
@property(nonatomic) NSRange markedSelection;
@property(nonatomic) NSString* mode;
@property(nonatomic) NSRect line;
@property(nonatomic) NSRange erased;           // 空の文で置き換えられた範囲
@property(nonatomic) NSRange selection;        // 文字を選んでいるとき (無ければ末尾)
@end

@implementation FakeClient
- (instancetype)init {
    if ((self = [super init])) {
        _text = [NSMutableString string];
        _marked = [[NSAttributedString alloc] init];
        _line = NSMakeRect(200, 500, 1, 20);
        _selection = NSMakeRange(NSNotFound, 0);
    }
    return self;
}
- (void)insertText:(id)s replacementRange:(NSRange)r {
    if ([s length] == 0) _erased = r;
    [_text appendString:[s isKindOfClass:NSAttributedString.class] ? [s string] : s];
    _marked = [[NSAttributedString alloc] init];
}
- (void)setMarkedText:(id)s selectionRange:(NSRange)sel replacementRange:(NSRange)r {
    if (r.location == NSNotFound && _selection.location != NSNotFound) r = _selection;
    if (r.location != NSNotFound) [_text deleteCharactersInRange:r];   // 置き換える文は消える (試験では末尾の文だけ)
    _selection = NSMakeRange(NSNotFound, 0);
    _marked = [s isKindOfClass:NSAttributedString.class] ? s : [[NSAttributedString alloc] initWithString:s];
    _markedSelection = sel;
}
- (NSRange)selectedRange { return _selection.location != NSNotFound ? _selection : NSMakeRange(_text.length, 0); }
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

// 設定を書く。元にするのは共通の既定に、Mac 版の既定 (ツリー表示オン) を足したもの
static shunti::Settings base() {
    shunti::Settings s;
    s.cand_tree = true;
    return s;
}
static void save(const shunti::Settings& s) { shunti::save_settings(user_dir() / "settings.json", s); }

static void spin(double sec) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:sec]]; }

static void click(NSView* v, NSPoint at) {
    const NSPoint p = [v convertPoint:at toView:nil];
    [v mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0 timestamp:0 windowNumber:v.window.windowNumber
                                   context:nil eventNumber:0 clickCount:1 pressure:0]];
}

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
        if (getenv("SHUNTI_USER_DIR")) std::filesystem::remove(user_dir() / "settings.json");   // 設定を保存していない人の既定から始める
        if (!getenv("SHUNTI_USER_DIR") || !core().conv.ok()) {
            fprintf(stderr, "SHUNTI_USER_DIR と SHUNTI_DATA_DIR (辞書とモデル) を決めてください\n");
            return 2;
        }
        // 前の試験の学習を引き継がない
        core().learning.clear();
        for (const char* f : {"unknown_words.json", "userdict.json"}) std::filesystem::remove(user_dir() / f);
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
                snapshot(argv[1], @"tree_light", NSAppearanceNameAqua);
                snapshot(argv[1], @"tree_dark", NSAppearanceNameDarkAqua);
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
            Driver d;   // 候補を選ぶ・木の札をマウスで選ぶ
            d.type("kikai ");
            NSString* first = d.c.marked.string;
            d.type(" ");
            check("space next", ![d.c.marked.string isEqualToString:first], d.c.marked.string);
            NSView* v = panel.view();
            // 上の札の真ん中をクリック (view は上が原点)
            const NSPoint p = [v convertPoint:NSMakePoint(NSMidX(v.bounds), 19) toView:nil];
            [v mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0 timestamp:0
                                       windowNumber:v.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:0]];
            d.enter();
            same("click selects first", d.take(), first);
        }
        {
            Driver d;   // 英数の入力ソースが無いとき: 確定して ABC などへ。戻ったらひらがなのまま
            int called = 0;
            bool switched = true;
            d.s.to_ascii = [&] { called++; return switched; };
            d.type("ka");
            check("eisu to ABC", d.press(kVK_JIS_Eisu, @"") && called == 1);
            same("eisu to ABC commits", d.take(), @"か");
            d.type("ka");
            same("japanese after ABC", d.c.marked.string, @"か");
            switched = false;   // 英数の入力ソースがあるとき・切り替えられないとき
            d.press(kVK_JIS_Eisu, @"");
            d.take();
            check("eisu own mode", called == 2 && !d.press(kVK_ANSI_K, @"k"));
            d.press(kVK_JIS_Kana, @"");
        }
        {
            Driver d;   // 確定の取り消し・再変換
            d.type("kikai ");
            d.enter();
            NSString* before = [d.c.text copy];
            check("undo eaten", d.press(kVK_Delete, @"\x7f", NSEventModifierFlagControl));
            check("undo removes text", d.c.text.length == 0 && d.c.marked.length > 0, d.c.marked.string);
            d.enter();
            same("undo then commit", d.c.text, before);
            [d.c.text appendString:@"。"];
            check("undo passes after edit", !d.press(kVK_Delete, @"\x7f", NSEventModifierFlagControl));
            d.c.text = [before mutableCopy];
            d.c.selection = NSMakeRange(0, before.length);
            const auto cs = NSEventModifierFlagControl | NSEventModifierFlagShift;
            check("reconvert eaten", d.press(kVK_ANSI_R, @"\x12", cs, @"R"));
            d.type(" ");
            check("reconvert next", d.c.text.length == 0 && ![d.c.marked.string isEqualToString:before], d.c.marked.string);
            d.press(kVK_Escape, @"\x1b");
            d.s.finish(d.client());
            d.c.text = [@"麒麟" mutableCopy];
            d.c.selection = NSMakeRange(0, 2);
            check("reconvert unknown passes", !d.press(kVK_ANSI_R, @"\x12", cs, @"R"));
        }
        {
            Driver d;   // ローマ字の表に足す・設定の読み直し・ライブ変換の遅延
            shunti::write_file_atomic(user_dir() / "romaji.tsv", "# 説明\nqa\tきゃん\n");
            shunti::Settings s;
            s.punct = 1;
            s.live_display = s.live_wait = true;
            shunti::save_settings(user_dir() / "settings.json", s);
            d.type("qa,");
            same("romaji.tsv and punct", d.c.marked.string, @"きゃん，");
            d.s.finish(d.client());
            d.take();
            d.type("kyouhaiitenki");
            same("live waits", d.c.marked.string, @"きょうはいいてんき");
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
            same("live after wait", d.c.marked.string, @"今日はいい天気");
            const CGFloat with_strip = NSHeight(panel.view().bounds);
            if (argc > 1) snapshot(argv[1], @"strip", NSAppearanceNameAqua);
            d.enter();
            same("live commit", d.take(), @"今日はいい天気");
            s.typed_strip = false;
            save(s);
            d.type("kyouhaiitenki");
            spin(0.5);
            check("reading strip", NSHeight(panel.view().bounds) < with_strip);
            d.enter();
            d.take();
            std::filesystem::remove(user_dir() / "romaji.tsv");
            save(base());
        }
        {
            Driver d;   // 長い文: 木が画面からはみ出さず、文節を移っても出たまま
            d.type("kinouhatomodatitoeiganiittekaimonowositekaragohanwotabetekaerimasitasorekaraienikaettehonwoyondenemasita ");
            const NSRect area = NSScreen.mainScreen.visibleFrame;
            bool in = true;
            for (int i = 0; i < 12; i++) {
                const NSRect f = panel.view().window.frame;
                in = in && panel.visible() && NSMinX(f) >= NSMinX(area) && NSMaxX(f) <= NSMaxX(area);
                if (i == 5 && argc > 1) snapshot(argv[1], @"tree_long", NSAppearanceNameAqua);
                d.press(kVK_RightArrow, @"\uF703");
            }
            check("long tree in screen", in);
            d.s.finish(d.client());
        }
        {
            Driver d;   // ツリー表示をオフにすると一覧で出す
            shunti::Settings s;
            s.cand_tree = false;
            shunti::save_settings(user_dir() / "settings.json", s);
            d.type("kikai ");
            NSString* first = d.c.marked.string;
            check("list has frame", panel.view().window.hasShadow);
            if (argc > 1) {
                snapshot(argv[1], @"convert_light", NSAppearanceNameAqua);
                snapshot(argv[1], @"convert_dark", NSAppearanceNameDarkAqua);
            }
            d.type(" ");
            NSView* v = panel.view();
            const NSPoint p = [v convertPoint:NSMakePoint(NSMidX(v.bounds), 14) toView:nil];   // 1 行目
            [v mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0 timestamp:0
                                       windowNumber:v.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:0]];
            d.enter();
            same("list click selects first", d.take(), first);
            save(base());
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
        {
            // キー配列: 押している間の物理キーは held で偽る
            std::set<uint16_t> held;
            auto key = [&](Driver& d, uint16_t code, NSEventType type, NSEventModifierFlags f = 0) {
                NSEvent* e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:f timestamp:NSProcessInfo.processInfo.systemUptime
                                          windowNumber:0 context:nil characters:@"x" charactersIgnoringModifiers:@"x" isARepeat:NO keyCode:code];
                return d.s.key(e, d.client());
            };
            auto s = base();
            s.layout = "naginata";
            save(s);
            Driver d;
            d.s.key_held = [&](uint16_t c) { return held.count(c) > 0; };
            // notify = 離した通知が届く。届かなくても、押しているかを尋ねて同じになる
            auto chord = [&](std::initializer_list<uint16_t> ks, bool notify) {
                for (uint16_t k : ks) { held.insert(k); check("layout eats", key(d, k, NSEventTypeKeyDown)); }
                spin(0.06);
                for (uint16_t k : ks) { held.erase(k); if (notify) check("layout eats up", key(d, k, NSEventTypeKeyUp)); }
                spin(0.06);
            };
            chord({kVK_ANSI_J, kVK_ANSI_F}, false);
            same("naginata chord", d.c.marked.string, @"が");
            chord({kVK_ANSI_J}, false);
            same("naginata single", d.c.marked.string, @"があ");
            chord({kVK_ANSI_U}, false);
            same("naginata backspace", d.c.marked.string, @"が");
            chord({kVK_ANSI_J, kVK_ANSI_F}, true);
            same("naginata with key up", d.c.marked.string, @"がが");
            held.insert(kVK_ANSI_J);
            key(d, kVK_ANSI_J, NSEventTypeKeyDown);
            d.enter();   // 決まる前に Enter
            held.clear();
            same("enter after pending", d.take(), @"ががあ");
            d.c.text = [@"文字" mutableCopy];
            chord({kVK_ANSI_U}, true);
            check("backspace when idle", d.c.erased.length == 1 && d.c.erased.location == 1);
            check("command passes", !key(d, kVK_ANSI_S, NSEventTypeKeyDown, NSEventModifierFlagCommand));
            d.take();

            s.layout = "azik";
            save(s);
            d.type("kz");
            same("azik", d.c.marked.string, @"かん");
            d.s.finish(d.client());
            d.take();
            s.layout = "onishi";
            save(s);
            chord({kVK_ANSI_W}, true);   // w の位置は l
            check("onishi", [d.c.marked.string isEqualToString:@"l"] || [d.c.marked.string isEqualToString:@"ｌ"], d.c.marked.string);
            d.press(kVK_Escape, @"\x1b");
            d.press(kVK_Escape, @"\x1b");
            save(base());
        }
        {
            Driver d;   // 新語追加の確認 (core_test の unknown notice と同じ打ち方)
            u16 tsv = u"しゅん\t俊\nち\t値\n";
            for (int i = 0; i < 40; i++) tsv += u"しゅんち\t亜" + u16(1, char16_t(0x4E00 + i)) + u"\n";
            core().dict.refresh();
            check("dict seeded", core().dict.import_text(tsv).first == 42);
            auto play = [&] {
                d.type("shunchi");
                d.press(kVK_Escape, @"\x1b");
                d.type("shun ");
                d.enter();
                d.type("chi ");
                d.enter();
                return d.take();
            };
            auto registered = [&] {
                core().dict.refresh();
                for (auto& e : core().dict.entries()) if (e.word == u"俊値" && e.pack == shunti::UNKNOWN_WORD_PACK) return true;
                return false;
            };
            same("notice pieces", play(), @"俊値");
            check("notice shown", panel.visible());
            if (argc > 1) {
                snapshot(argv[1], @"notice_light", NSAppearanceNameAqua);
                snapshot(argv[1], @"notice_dark", NSAppearanceNameDarkAqua);
            }
            check("esc closes notice", d.press(kVK_Escape, @"\x1b") && !panel.visible() && !registered());
            std::filesystem::remove(user_dir() / "unknown_words.json");
            play();
            NSView* v = panel.view();
            click(v, NSMakePoint(26, NSMaxY(v.bounds) - 16));   // 左のボタン = 追加
            check("add registers word", !panel.visible() && registered());
        }
        printf(failures ? "%d FAILED\n" : "all ok\n", failures);
    }
    return failures ? 1 : 0;
}
