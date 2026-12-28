// 設定の窓の部品を動かして、settings.json と userdict.json に書かれるかを確かめる。
//   SHUNTI_USER_DIR=<作業用> settings_test [窓の絵を書くフォルダ]
#include <cstdio>
#include <cstdlib>
#include <filesystem>

#include "../../core/settings.h"
#include "../../core/store.h"
#include "../src/settings_window.h"
#include "../src/user_dir.h"

using namespace shunti;

static int failures = 0;
static void check(const char* name, bool ok) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    if (!ok) failures++;
}

// 部品を種類と表示で探す
static NSView* find(NSView* v, Class k, NSString* title) {
    if ([v isKindOfClass:k]) {
        if ([v isKindOfClass:NSPopUpButton.class]) {
            if ([[(NSPopUpButton*)v itemTitles] containsObject:title]) return v;
        } else if ([v isKindOfClass:NSButton.class]) {
            if ([[(NSButton*)v title] isEqualToString:title]) return v;
        } else if ([v isKindOfClass:NSTextField.class]) {
            if ([[(NSTextField*)v placeholderString] isEqualToString:title]) return v;
        } else if (!title) {
            return v;
        }
    }
    for (NSView* s in v.subviews)
        if (NSView* r = find(s, k, title)) return r;
    return nil;
}

static void choose(NSView* root, NSString* item) {
    NSPopUpButton* p = (NSPopUpButton*)find(root, NSPopUpButton.class, item);
    [p selectItemWithTitle:item];
    [p sendAction:p.action to:p.target];
}

int main(int argc, const char* argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (!getenv("SHUNTI_USER_DIR")) return 2;
        const auto dir = mac::user_dir();
        std::filesystem::remove(dir / "settings.json");
        std::filesystem::remove(dir / "userdict.json");
        std::filesystem::create_directories(dir / "userdict.d");
        write_file_atomic(dir / "userdict.d" / "extra.json", "[{\"r\":\"ついか\",\"w\":\"追加辞書の語\"}]");
        ShuntiSettingsController* c = [[ShuntiSettingsController alloc] init];
        NSTabView* tabs = c.tabs;

        [tabs selectTabViewItemAtIndex:0];
        NSView* v = tabs.selectedTabViewItem.view;
        check("tree on by default", [(NSButton*)find(v, NSButton.class, @"変換候補をツリー状に表示する") state] == NSControlStateValueOn);
        choose(v, @"軽量 (XS6)");
        choose(v, @"打つ手が止まってから");
        choose(v, @"，．");
        choose(v, @"強め");
        choose(v, @"7");
        choose(v, @"ダーク");
        [(NSButton*)find(v, NSButton.class, @"数字を全角で入力する") performClick:nil];
        [(NSButton*)find(v, NSButton.class, @"変換候補をツリー状に表示する") performClick:nil];
        Settings s;
        check("settings.json", load_settings(dir / "settings.json", s));
        check("popups", s.model == "light" && s.live_display && s.live_wait && s.punct == 1 && s.typo_fix && s.typo_level == 2 &&
                            s.page_size == 7 && s.theme == "dark");
        check("checkbox", s.digits_fullwidth && !s.cand_tree);
        check("others keep default", s.live && s.space_fullwidth && s.latin_auto);

        [tabs selectTabViewItemAtIndex:1];
        v = tabs.selectedTabViewItem.view;
        check("layouts listed", [(NSPopUpButton*)find(v, NSPopUpButton.class, @"ローマ字 (標準)") numberOfItems] == 34);
        choose(v, @"NICOLA (親指シフト)");
        choose(v, @"スペース・かな");
        choose(v, @"直接入力 (すぐ確定)");
        choose(v, @"2026/1/7");
        [(NSButton*)find(v, NSButton.class, @"日付の曜日のカッコを全角にする") performClick:nil];
        load_settings(dir / "settings.json", s);
        check("layout and details", s.layout == "nicola" && s.layout_thumbs == 2 && s.numpad == 3 && s.date_top == 7 && s.date_full_paren);
        choose(v, @"ローマ字 (標準)");
        load_settings(dir / "settings.json", s);
        check("layout off", s.layout.empty());

        [tabs selectTabViewItemAtIndex:2];
        v = tabs.selectedTabViewItem.view;
        auto add = [&](NSString* r, NSString* w, NSString* pos) {
            [(NSTextField*)find(v, NSTextField.class, @"読み (ひらがな)") setStringValue:r];
            [(NSTextField*)find(v, NSTextField.class, @"単語") setStringValue:w];
            [(NSPopUpButton*)find(v, NSPopUpButton.class, pos) selectItemWithTitle:pos];
            [(NSButton*)find(v, NSButton.class, @"追加") performClick:nil];
        };
        add(@"ぞりちゃん", @"ゾリちゃん", @"人名");
        add(@"ぐぐる", @"ググる", @"動詞 (五段)");
        UserDict d(dir / "userdict.json");
        d.refresh();
        check("add words", d.entries().size() == 2 && d.entries()[0].word == u"ゾリちゃん" && d.entries()[0].pos == "person");
        NSTableView* t = (NSTableView*)find(v, NSTableView.class, nil);
        check("table shows words", t.numberOfRows == 2);
        if (argc > 1) {   // 消す前に絵にする
            for (NSInteger i = 0; i < tabs.numberOfTabViewItems; i++) {
                [tabs selectTabViewItemAtIndex:i];
                NSView* root = c.window.contentView;
                [root layoutSubtreeIfNeeded];
                NSBitmapImageRep* rep = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
                [root cacheDisplayInRect:root.bounds toBitmapImageRep:rep];
                [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                    writeToFile:[NSString stringWithFormat:@"%s/settings_%ld.png", argv[1], long(i)] atomically:YES];
            }
            [tabs selectTabViewItemAtIndex:2];
        }
        [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [(NSButton*)find(v, NSButton.class, @"選んだ語を削除") performClick:nil];
        d.refresh();
        check("remove word", d.entries().size() == 1 && t.numberOfRows == 1);

        // パック: 見る所を替えると、一覧と追加する先が替わる
        d.move_to_pack({{u"ぐぐる", u"ググる"}}, "仕事");
        [c windowDidBecomeKey:[NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:nil]];
        choose(v, @"仕事 (1)");
        check("pack scope", t.numberOfRows == 1 && [(NSButton*)find(v, NSButton.class, @"名前を変える…") isEnabled]);
        add(@"ぎじろく", @"議事録", @"名詞");
        d.refresh();
        check("add into pack", t.numberOfRows == 2 && d.entries().back().pack == "仕事");
        choose(v, @"未収録 (0)");
        check("loose scope", t.numberOfRows == 0 && ![(NSButton*)find(v, NSButton.class, @"名前を変える…") isEnabled]);
        choose(v, @"追加の辞書 (読むだけ) (1)");
        check("extra dictionary is read only", t.numberOfRows == 1 && ![(NSButton*)find(v, NSButton.class, @"追加") isEnabled]);

        [tabs selectTabViewItemAtIndex:3];
        [(NSButton*)find(tabs.selectedTabViewItem.view, NSButton.class, @"学習を一時的に止める") performClick:nil];
        [(NSButton*)find(tabs.selectedTabViewItem.view, NSButton.class, @"未知語を覚える") performClick:nil];
        load_settings(dir / "settings.json", s);
        check("private mode", s.private_mode && !s.learn_unknown_words && s.infer_readings && s.model == "light");
        printf(failures ? "%d FAILED\n" : "all ok\n", failures);
    }
    return failures ? 1 : 0;
}
