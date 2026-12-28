#include "settings_window.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "../../core/flow.h"
#include "../../core/settings.h"
#include "../../core/store.h"
#include "../../core/text.h"
#include "defaults.h"
#include "layout_input.h"
#include "user_dir.h"

using namespace shunti;
namespace fs = std::filesystem;

namespace {

NSString* ns(const u16& s) { return [NSString stringWithCharacters:reinterpret_cast<const unichar*>(s.data()) length:s.size()]; }
NSString* ns(const std::string& s) { return [NSString stringWithUTF8String:s.c_str()] ?: @""; }
u16 to_u16(NSString* s) { return from_utf8(s.UTF8String ?: ""); }

struct PosItem { NSString* label; const char* pos; const char* group; };
const std::vector<PosItem>& pos_items() {   // Windows 版の登録の画面と同じ並び
    static const std::vector<PosItem> P = {
        {@"名詞", "noun", ""}, {@"英字の語", "latin", ""}, {@"短縮よみ", "abbrev", ""}, {@"顔文字", "kaomoji", ""}, {@"人名", "person", ""},
        {@"地名", "place", ""}, {@"固有名詞・組織", "org", ""}, {@"動詞 (五段)", "verb", "godan"}, {@"動詞 (一段)", "verb", "ichidan"},
        {@"形容詞", "adjective", ""}, {@"副詞", "adverb", ""}, {@"感動詞", "interjection", ""},
    };
    return P;
}

NSString* pos_label(const UserDict::Entry& e) {
    for (const PosItem& p : pos_items())
        if (e.pos == p.pos && (!*p.group || e.group == p.group)) return p.label;
    return e.pos == "verb" ? @"動詞 (五段)" : ns(e.pos);
}

// 配ったキー配列の表: 設定アプリは ShuntiIME.app/Contents/Applications の中にある
fs::path layouts_dir() {
    if (const char* e = getenv("SHUNTI_LAYOUTS_DIR"); e && *e) return e;
    return fs::path(NSBundle.mainBundle.bundlePath.fileSystemRepresentation).parent_path().parent_path() / "Resources" / "layouts";
}

// ユーザー辞書の一覧で見ている所
struct DictScope {
    enum Kind { All, Loose, Pack, Extra } kind = All;
    std::string name;   // Pack のとき
    bool operator==(const DictScope& o) const { return kind == o.kind && name == o.name; }
};

}  // namespace

// 部品と、変えたときにすること
@interface ShuntiControlTarget : NSObject {
@public
    std::function<void()> action_;
}
- (void)fire:(id)sender;
@end
@implementation ShuntiControlTarget
- (void)fire:(id)sender { if (action_) action_(); }
@end

@interface ShuntiSettingsController () <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>
@end

@implementation ShuntiSettingsController {
    fs::path dir_;
    Settings s_;
    std::unique_ptr<UserDict> dict_;
    std::vector<UserDict::Entry> shown_;   // 一覧に出している語 (検索で絞ったもの)
    NSMutableArray* targets_;
    NSTableView* table_;
    NSSearchField* search_;
    NSTextField *reading_, *word_, *count_;
    NSPopUpButton* pos_;
    std::vector<DictScope> scopes_;        // 見る所 (scope_ の項目ごと)
    std::string new_pack_;                 // 作ったばかりで、まだ語の無いパック
    NSPopUpButton* scope_;
    NSButton *remove_, *move_, *rename_, *delete_pack_, *add_;
    std::vector<shunti::mac::LayoutInfo> layouts_;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    dir_ = shunti::mac::user_dir();
    load_settings(dir_ / "settings.json", s_);
    s_.cand_tree = shunti::mac::cand_tree_on(dir_, s_);
    dict_ = std::make_unique<UserDict>(dir_ / "userdict.json");
    dict_->refresh();
    targets_ = [NSMutableArray array];

    _tabs = [[NSTabView alloc] init];
    [self addTab:@"入力と変換" view:[self generalView]];
    [self addTab:@"キー配列と詳細" view:[self advancedView]];
    [self addTab:@"ユーザー辞書" view:[self dictView]];
    [self addTab:@"学習" view:[self learnView]];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 600)
                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    _window.title = @"shunti IME の設定";
    _window.releasedWhenClosed = NO;
    _window.delegate = self;
    NSView* root = _window.contentView;
    _tabs.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:_tabs];
    [NSLayoutConstraint activateConstraints:@[
        [_tabs.topAnchor constraintEqualToAnchor:root.topAnchor constant:12],
        [_tabs.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-12],
        [_tabs.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:12],
        [_tabs.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-12],
    ]];
    [self reloadDict];
    return self;
}

- (void)windowDidBecomeKey:(NSNotification*)n {   // ほかで変えた分 (手で書き換えたファイルなど) を取り込む
    if (dict_->refresh()) [self reloadDict];
}

- (void)addTab:(NSString*)label view:(NSView*)v {
    NSTabViewItem* t = [[NSTabViewItem alloc] initWithIdentifier:label];
    t.label = label;
    NSView* box = [[NSView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:box.topAnchor constant:14],
        [v.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
        [v.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16],
        [v.bottomAnchor constraintLessThanOrEqualToAnchor:box.bottomAnchor constant:-14],
    ]];
    t.view = box;
    [_tabs addTabViewItem:t];
}

// ---------------------------------------------------------------- 部品

- (void)on:(NSControl*)c action:(std::function<void()>)f {
    ShuntiControlTarget* t = [[ShuntiControlTarget alloc] init];
    t->action_ = std::move(f);
    [targets_ addObject:t];
    c.target = t;
    c.action = @selector(fire:);
}

- (void)save {
    if (!save_settings(dir_ / "settings.json", s_)) [self alert:@"設定を保存できませんでした。" info:@""];
}

- (NSButton*)check:(NSString*)title value:(bool*)v {
    NSButton* b = [NSButton checkboxWithTitle:title target:nil action:nil];
    b.state = *v ? NSControlStateValueOn : NSControlStateValueOff;
    __weak ShuntiSettingsController* weak = self;
    __weak NSButton* wb = b;
    [self on:b action:[weak, wb, v] {
        *v = wb.state == NSControlStateValueOn;
        [weak save];
    }];
    return b;
}

- (NSPopUpButton*)popup:(NSArray<NSString*>*)items selected:(int)sel set:(std::function<void(int)>)f {
    NSPopUpButton* p = [[NSPopUpButton alloc] init];
    [p addItemsWithTitles:items];
    [p selectItemAtIndex:sel];
    __weak ShuntiSettingsController* weak = self;
    __weak NSPopUpButton* wp = p;
    [self on:p action:[weak, wp, f] {
        f(int(wp.indexOfSelectedItem));
        [weak save];
    }];
    return p;
}

- (NSButton*)button:(NSString*)title action:(std::function<void()>)f {
    NSButton* b = [NSButton buttonWithTitle:title target:nil action:nil];
    [self on:b action:std::move(f)];
    return b;
}

static NSTextField* note(NSString* s) {
    NSTextField* t = [NSTextField wrappingLabelWithString:s];
    t.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    t.textColor = NSColor.secondaryLabelColor;
    t.selectable = NO;
    t.preferredMaxLayoutWidth = 480;
    return t;
}

static NSStackView* column(NSArray<NSView*>* views, CGFloat gap) {
    NSStackView* s = [NSStackView stackViewWithViews:views];
    s.orientation = NSUserInterfaceLayoutOrientationVertical;
    s.alignment = NSLayoutAttributeLeading;
    s.spacing = gap;
    return s;
}

static NSStackView* row(NSArray<NSView*>* views) {
    NSStackView* s = [NSStackView stackViewWithViews:views];
    s.spacing = 8;
    return s;
}

- (void)alert:(NSString*)message info:(NSString*)info {
    NSAlert* a = [[NSAlert alloc] init];
    a.messageText = message;
    a.informativeText = info;
    [a beginSheetModalForWindow:_window completionHandler:nil];
}

- (void)confirm:(NSString*)message info:(NSString*)info button:(NSString*)button then:(void (^)(void))then {
    NSAlert* a = [[NSAlert alloc] init];
    a.alertStyle = NSAlertStyleWarning;
    a.messageText = message;
    a.informativeText = info;
    [a addButtonWithTitle:button].hasDestructiveAction = YES;
    [a addButtonWithTitle:@"キャンセル"];
    [a beginSheetModalForWindow:_window
              completionHandler:^(NSModalResponse r) {
                  if (r == NSAlertFirstButtonReturn) then();
              }];
}

// ---------------------------------------------------------------- 入力と変換

- (NSView*)generalView {
    Settings* s = &s_;
    NSPopUpButton* model = [self popup:@[ @"標準 (S9)　推奨", @"軽量 (XS6)" ] selected:s->model == "light" set:[s](int i) {
        s->model = i ? "light" : "standard";
    }];
    NSPopUpButton* live = [self popup:@[ @"オフ (スペースで変換)", @"オン", @"打つ手が止まってから" ]
                             selected:!s->live_display ? 0 : s->live_wait ? 2 : 1
                                  set:[s](int i) {
                                      s->live_display = i > 0;
                                      s->live_wait = i == 2;
                                  }];
    NSPopUpButton* punct = [self popup:@[ @"、。", @"，．", @"、．", @"，。" ] selected:s->punct set:[s](int i) { s->punct = i; }];
    NSPopUpButton* typo = [self popup:@[ @"オフ", @"控えめ", @"普通", @"強め" ] selected:s->typo_fix ? s->typo_level + 1 : 0 set:[s](int i) {
        s->typo_fix = i > 0;
        if (i > 0) s->typo_level = i - 1;
    }];
    NSPopUpButton* page = [self popup:@[ @"5", @"6", @"7", @"8", @"9" ] selected:s->page_size - 5 set:[s](int i) { s->page_size = i + 5; }];
    NSPopUpButton* theme = [self popup:@[ @"macOS の設定に合わせる", @"ライト", @"ダーク" ]
                              selected:s->theme == "light" ? 1 : s->theme == "dark" ? 2 : 0
                                   set:[s](int i) { s->theme = i == 1 ? "light" : i == 2 ? "dark" : "auto"; }];
    auto label = [](NSString* t) { return [NSTextField labelWithString:t]; };
    NSGridView* grid = [NSGridView gridViewWithViews:@[
        @[ label(@"変換モデル:"), model ],
        @[ label(@"ライブ変換:"), live ],
        @[ label(@"打ち間違いの直し:"), typo ],
        @[ label(@"句読点:"), punct ],
        @[ label(@"候補の窓の数:"), page ],
        @[ label(@"候補の窓の色:"), theme ],
    ]];
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
    grid.rowSpacing = 8;
    NSArray* checks = @[
        [self check:@"入力中も変換候補を表示する" value:&s->live],
        [self check:@"ライブ変換のとき、打った読みを候補の窓に出す" value:&s->typed_strip],
        [self check:@"変換候補をツリー状に表示する" value:&s->cand_tree],
        [self check:@"変換する範囲を直近の文字に絞る (軽量化)" value:&s->live_commit],
        [self check:@"何も入力していないときのスペースを全角にする" value:&s->space_fullwidth],
        [self check:@"数字を全角で入力する" value:&s->digits_fullwidth],
        [self check:@"句読点を打ったら確定する" value:&s->punct_commit],
        [self check:@"スペースキーで変換せず空白を入力する" value:&s->space_literal],
        [self check:@"英字を自動で打ち分ける" value:&s->latin_auto],
        [self check:@"大文字で打ち始めたら英字のままにする" value:&s->caps_alpha],
        [self check:@"変換候補に言い換えを出す" value:&s->rephrase],
        [self check:@"敬語や慣用句の誤りを直した候補を出す" value:&s->proofread],
    ];
    return column(@[ grid, column(checks, 7), note(@"次に入力を始めたときから反映されます。") ], 18);
}

// ---------------------------------------------------------------- キー配列と詳細

static NSString* layout_note(const std::vector<shunti::mac::LayoutInfo>& list, const std::string& id) {
    for (const auto& l : list) {
        if (l.id != id) continue;
        NSString* kind = l.kind == Layout::Kind::Letters  ? @"英字の位置を入れ替えて、ローマ字で打ちます。"
                         : l.kind == Layout::Kind::Romaji ? @"ローマ字の綴りを足します。"
                         : l.kind == Layout::Kind::Kana   ? @"かなを直接打ちます。"
                                                          : @"同時押しでかなを打ちます。";
        return l.author.empty() ? kind : [kind stringByAppendingFormat:@"作者: %@", ns(l.author)];
    }
    return @"ふつうのローマ字入力です。";
}

- (NSView*)advancedView {
    Settings* s = &s_;
    layouts_ = shunti::mac::list_layouts(dir_, layouts_dir());
    NSMutableArray* names = [NSMutableArray arrayWithObject:@"ローマ字 (標準)"];
    int now = 0;
    for (size_t i = 0; i < layouts_.size(); i++) {
        NSString* n = ns(layouts_[i].name);
        [names addObject:[names containsObject:n] ? [n stringByAppendingFormat:@" [%@]", ns(layouts_[i].id)] : n];   // 同じ名前は 1 つにまとめられてしまう
        if (layouts_[i].id == s->layout) now = int(i) + 1;
    }
    NSTextField* about = note(layout_note(layouts_, s->layout));
    __weak ShuntiSettingsController* weak = self;
    NSPopUpButton* layout = [self popup:names selected:now set:[weak, s, about](int i) {
        ShuntiSettingsController* me = weak;
        if (!me) return;
        s->layout = i > 0 ? me->layouts_[size_t(i - 1)].id : "";
        about.stringValue = layout_note(me->layouts_, s->layout);
    }];
    NSPopUpButton* thumbs = [self popup:@[ @"英数・かな", @"英数・スペース", @"スペース・かな" ] selected:std::clamp(s->layout_thumbs, 0, 2)
                                    set:[s](int i) { s->layout_thumbs = i; }];
    NSPopUpButton* numpad = [self popup:@[ @"半角", @"数字の設定に合わせる", @"全角", @"直接入力 (すぐ確定)" ] selected:std::clamp(s->numpad, 0, 3)
                                    set:[s](int i) { s->numpad = i; }];
    NSPopUpButton* date = [self popup:@[ @"決めない (いつもの並び)", @"2026年1月7日", @"2026年1月7日(木)", @"1月7日", @"1月7日(木)", @"1月7日(木曜日)", @"1/7",
                                         @"1/7(木)", @"2026/1/7", @"2026-1-7", @"令和8年1月7日", @"令和8年1月7日(木)", @"20260107", @"260107" ]
                             selected:std::clamp(s->date_top, -1, 12) + 1
                                  set:[s](int i) { s->date_top = i - 1; }];
    auto label = [](NSString* t) { return [NSTextField labelWithString:t]; };
    auto form = [](NSArray* rows) {
        NSGridView* g = [NSGridView gridViewWithViews:rows];
        [g columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        g.rowAlignment = NSGridRowAlignmentFirstBaseline;
        g.rowSpacing = 8;
        return g;
    };
    return column(@[
        column(@[ form(@[ @[ label(@"キー配列:"), layout ], @[ label(@"親指キー:"), thumbs ] ]), about,
                  [self check:@"親指キーを押したまま続けて打つ (連続シフト)" value:&s->layout_continuous],
                  [self check:@"親指キーだけを押したら、本来のキーとして使う" value:&s->layout_thumb_tap],
                  [self check:@"押しっぱなしで文字を繰り返す" value:&s->layout_repeat],
                  note(@"親指キーは NICOLA などの親指シフトの配列で使います。自分の配列は、保存先のフォルダに layout_名前.tsv を置くと、次に設定を開いたときに選べます。") ], 7),
        column(@[ form(@[ @[ label(@"テンキー:"), numpad ], @[ label(@"日付の候補の先頭:"), date ] ]),
                  [self check:@"日付の曜日のカッコを全角にする" value:&s->date_full_paren] ], 7),
        note(@"次に入力を始めたときから反映されます。"),
    ], 22);
}

// ---------------------------------------------------------------- ユーザー辞書

- (NSView*)dictView {
    __weak ShuntiSettingsController* weak = self;
    search_ = [[NSSearchField alloc] init];
    scope_ = [[NSPopUpButton alloc] init];
    [self on:scope_ action:[weak] { [weak fillTable]; }];
    search_.placeholderString = @"読みか単語で探す";
    search_.delegate = self;
    count_ = [NSTextField labelWithString:@""];
    count_.textColor = NSColor.secondaryLabelColor;

    table_ = [[NSTableView alloc] init];
    table_.allowsMultipleSelection = YES;
    table_.usesAlternatingRowBackgroundColors = YES;
    for (NSArray* c in @[ @[ @"reading", @"読み", @140 ], @[ @"word", @"単語", @150 ], @[ @"pos", @"品詞", @90 ], @[ @"pack", @"パック", @80 ] ]) {
        NSTableColumn* col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        col.editable = NO;
        [table_ addTableColumn:col];
    }
    table_.dataSource = self;
    table_.delegate = self;
    NSScrollView* scroll = [[NSScrollView alloc] init];
    scroll.documentView = table_;
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;

    reading_ = [[NSTextField alloc] init];
    reading_.placeholderString = @"読み (ひらがな)";
    word_ = [[NSTextField alloc] init];
    word_.placeholderString = @"単語";
    pos_ = [[NSPopUpButton alloc] init];
    for (const PosItem& p : pos_items()) [pos_ addItemWithTitle:p.label];
    add_ = [self button:@"追加" action:[weak] { [weak addWord]; }];
    NSStackView* form = row(@[ reading_, word_, pos_, add_ ]);
    remove_ = [self button:@"選んだ語を削除" action:[weak] { [weak removeWords]; }];
    move_ = [self button:@"選んだ語を移す…" action:[weak] { [weak moveWords]; }];
    rename_ = [self button:@"名前を変える…" action:[weak] { [weak renamePack]; }];
    delete_pack_ = [self button:@"パックを消す…" action:[weak] { [weak deletePack]; }];
    NSStackView* tools = row(@[
        remove_, move_,
        [self button:@"ファイルから登録…" action:[weak] { [weak importWords]; }],
        [self button:@"書き出す…" action:[weak] { [weak exportWords]; }],
    ]);
    NSStackView* top = row(@[ scope_, search_, count_ ]);
    NSStackView* packs = row(@[
        [self button:@"新しいパック…" action:[weak] { [weak newPack]; }],
        rename_, delete_pack_,
        [self button:@"追加の辞書のフォルダを開く" action:[weak] { [weak openExtra]; }],
    ]);
    NSStackView* v = column(@[ top, packs, scroll, form, tools,
                               note(@"動詞・形容詞は終止形で登録します。MS-IME の一覧 (.txt)、Google 日本語入力の書き出し、CSV を読み込めます。追加の辞書のフォルダに置いた .json は、読むだけの辞書として変換に使います。") ], 10);
    [NSLayoutConstraint activateConstraints:@[
        [search_.widthAnchor constraintEqualToConstant:190],
        [scope_.widthAnchor constraintLessThanOrEqualToConstant:210],
        [scroll.heightAnchor constraintEqualToConstant:300],
        [scroll.widthAnchor constraintEqualToAnchor:v.widthAnchor],
        [form.widthAnchor constraintEqualToAnchor:v.widthAnchor],
        [reading_.widthAnchor constraintEqualToAnchor:word_.widthAnchor],
    ]];
    return v;
}

- (DictScope)scope {
    const NSInteger i = scope_.indexOfSelectedItem;
    return i >= 0 && size_t(i) < scopes_.size() ? scopes_[size_t(i)] : DictScope{};
}

// 登録・取り込みを入れるパック (パックを見ているとき以外は未収録)
- (std::string)targetPack {
    const DictScope s = [self scope];
    return s.kind == DictScope::Pack ? s.name : std::string();
}

- (std::vector<std::string>)packNames {
    std::vector<std::string> names = dict_->packs();
    if (!new_pack_.empty() && std::find(names.begin(), names.end(), new_pack_) == names.end()) names.push_back(new_pack_);
    std::sort(names.begin(), names.end());
    return names;
}

- (void)reloadDict { [self reloadDictAt:[self scope]]; }

- (void)reloadDictAt:(DictScope)keep {
    scopes_.clear();
    [scope_ removeAllItems];
    auto add = [&](DictScope s, NSString* title) {
        size_t n = s.kind == DictScope::Extra ? dict_->extra_entries().size() : 0;
        if (s.kind != DictScope::Extra)
            for (const auto& e : dict_->entries()) n += s.kind == DictScope::All || e.pack == s.name;   // 未収録は名前が空
        scopes_.push_back(s);
        // addItemWithTitle は同じ表示の項目を 1 つにまとめるので、メニューに直接足す
        [scope_.menu addItem:[[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@ (%zu)", title, n] action:nil keyEquivalent:@""]];
    };
    add({DictScope::All, ""}, @"すべて");
    add({DictScope::Loose, ""}, @"未収録");
    for (const auto& n : [self packNames]) add({DictScope::Pack, n}, ns(n));
    if (!dict_->extra_entries().empty()) add({DictScope::Extra, ""}, @"追加の辞書 (読むだけ)");
    const auto it = std::find(scopes_.begin(), scopes_.end(), keep);
    [scope_ selectItemAtIndex:it == scopes_.end() ? 0 : it - scopes_.begin()];
    [self fillTable];
}

- (void)fillTable {
    const u16 q = to_u16(search_.stringValue);
    const DictScope s = [self scope];
    shown_.clear();
    for (const auto& e : s.kind == DictScope::Extra ? dict_->extra_entries() : dict_->entries()) {
        if ((s.kind == DictScope::Loose || s.kind == DictScope::Pack) && e.pack != s.name) continue;
        if (q.empty() || e.reading.find(q) != u16::npos || e.word.find(q) != u16::npos) shown_.push_back(e);
    }
    count_.stringValue = [NSString stringWithFormat:@"%zu 語", shown_.size()];
    [table_ reloadData];
    const bool extra = s.kind == DictScope::Extra;
    remove_.enabled = move_.enabled = add_.enabled = !extra;
    rename_.enabled = delete_pack_.enabled = s.kind == DictScope::Pack;
}

- (void)controlTextDidChange:(NSNotification*)n {
    if (n.object == search_) [self fillTable];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView*)t { return NSInteger(shown_.size()); }

- (id)tableView:(NSTableView*)t objectValueForTableColumn:(NSTableColumn*)c row:(NSInteger)r {
    if (r < 0 || size_t(r) >= shown_.size()) return @"";
    const auto& e = shown_[size_t(r)];
    if ([c.identifier isEqualToString:@"reading"]) return ns(e.reading);
    if ([c.identifier isEqualToString:@"word"]) return ns(e.word);
    if ([c.identifier isEqualToString:@"pack"]) return e.pack.empty() ? @"" : ns(e.pack);
    return pos_label(e);
}

- (std::vector<std::pair<u16, u16>>)selectedWords {
    std::vector<std::pair<u16, u16>> items;
    NSIndexSet* rows = table_.selectedRowIndexes;
    for (NSUInteger i = rows.firstIndex; i != NSNotFound; i = [rows indexGreaterThanIndex:i])
        if (i < shown_.size()) items.emplace_back(shown_[i].reading, shown_[i].word);
    return items;
}

// 名前を 1 行で聞く。空のまま・取り消したときは then を呼ばない
- (void)ask:(NSString*)message value:(NSString*)value then:(void (^)(std::string))then {
    NSAlert* a = [[NSAlert alloc] init];
    a.messageText = message;
    NSTextField* f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
    f.stringValue = value;
    a.accessoryView = f;
    [a addButtonWithTitle:@"OK"];
    [a addButtonWithTitle:@"キャンセル"];
    a.window.initialFirstResponder = f;
    [a beginSheetModalForWindow:_window
              completionHandler:^(NSModalResponse r) {
                  NSString* t = [f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                  if (r == NSAlertFirstButtonReturn && t.length) then(t.UTF8String);
              }];
}

- (void)newPack {
    [self ask:@"新しいパックの名前" value:@"" then:^(std::string name) {
        self->new_pack_ = name;
        [self reloadDictAt:DictScope{DictScope::Pack, name}];
    }];
}

- (void)renamePack {
    const DictScope s = [self scope];
    if (s.kind != DictScope::Pack) return;
    [self ask:@"パックの新しい名前" value:ns(s.name) then:^(std::string name) {
        if (name == s.name) return;
        if (self->new_pack_ == s.name) self->new_pack_ = name;
        self->dict_->rename_pack(s.name, name);
        [self reloadDictAt:DictScope{DictScope::Pack, name}];
    }];
}

- (void)deletePack {
    const DictScope s = [self scope];
    if (s.kind != DictScope::Pack) return;
    NSAlert* a = [[NSAlert alloc] init];
    a.alertStyle = NSAlertStyleWarning;
    a.messageText = [NSString stringWithFormat:@"パック「%@」を消しますか？", ns(s.name)];
    a.informativeText = @"「語は残す」を選ぶと、中の語は未収録に戻ります。語も消すと、元に戻せません。";
    [a addButtonWithTitle:@"語は残す"];
    [a addButtonWithTitle:@"語も消す"].hasDestructiveAction = YES;
    [a addButtonWithTitle:@"キャンセル"];
    [a beginSheetModalForWindow:_window
              completionHandler:^(NSModalResponse r) {
                  if (r != NSAlertFirstButtonReturn && r != NSAlertSecondButtonReturn) return;
                  if (self->new_pack_ == s.name) self->new_pack_.clear();
                  self->dict_->remove_pack(s.name, r == NSAlertSecondButtonReturn);
                  [self reloadDictAt:DictScope{}];
              }];
}

- (void)moveWords {
    const auto items = [self selectedWords];
    if (items.empty()) return;
    NSMenu* m = [[NSMenu alloc] init];
    auto add = [&](NSString* title, std::string pack) {
        NSMenuItem* i = [[NSMenuItem alloc] initWithTitle:title action:@selector(fire:) keyEquivalent:@""];
        ShuntiControlTarget* t = [[ShuntiControlTarget alloc] init];
        __weak ShuntiSettingsController* weak = self;
        t->action_ = [weak, items, pack] { [weak move:items to:pack]; };
        i.target = t;
        i.representedObject = t;   // target は弱い参照なので、メニューがある間は持っておく
        [m addItem:i];
    };
    add(@"未収録", "");
    for (const auto& n : [self packNames]) add(ns(n), n);
    [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, move_.bounds.size.height + 4) inView:move_];
}

- (void)move:(const std::vector<std::pair<u16, u16>>&)items to:(const std::string&)pack {
    dict_->move_to_pack(items, pack);
    [self reloadDict];
}

- (void)openExtra {
    std::error_code ec;
    fs::create_directories(dict_->extra_dir(), ec);
    [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:ns(dict_->extra_dir().string())]];
}

- (void)addWord {
    const PosItem& p = pos_items()[size_t(pos_.indexOfSelectedItem)];
    const std::string err = dict_->add(to_u16(reading_.stringValue), to_u16(word_.stringValue), p.pos, p.group, [self targetPack]);
    if (!err.empty()) return [self alert:@"登録できませんでした。" info:ns(err)];
    reading_.stringValue = word_.stringValue = @"";
    [self reloadDict];
    [_window makeFirstResponder:reading_];
}

- (void)removeWords {
    const auto items = [self selectedWords];
    if (items.empty()) return;
    dict_->remove_many(items);
    [table_ deselectAll:nil];
    [self reloadDict];
}

- (void)importWords {
    NSOpenPanel* p = [NSOpenPanel openPanel];
    p.message = @"登録する辞書のファイルを選んでください";
    [p beginSheetModalForWindow:_window
              completionHandler:^(NSModalResponse r) {
                  if (r != NSModalResponseOK) return;
                  NSStringEncoding enc;   // MS-IME の一覧は UTF-16、ほかは UTF-8 (古いものは Shift_JIS)
                  NSString* t = [NSString stringWithContentsOfURL:p.URL usedEncoding:&enc error:nil]
                                    ?: [NSString stringWithContentsOfURL:p.URL encoding:NSUTF8StringEncoding error:nil]
                                    ?: [NSString stringWithContentsOfURL:p.URL encoding:NSShiftJISStringEncoding error:nil];
                  dispatch_async(dispatch_get_main_queue(), ^{   // 前のシートが閉じてから知らせる
                      if (!t) return [self alert:@"ファイルを開けませんでした。" info:@""];
                      const auto res = self->dict_->import_text(to_u16(t), [self targetPack]);
                      NSMutableString* bad = [NSMutableString string];
                      for (size_t i = 0; i < res.second.size() && i < 10; i++) [bad appendFormat:@"%@\n", ns(res.second[i])];
                      if (res.second.size()) [bad insertString:[NSString stringWithFormat:@"登録できなかった行 (%zu):\n", res.second.size()] atIndex:0];
                      [self reloadDict];
                      [self alert:[NSString stringWithFormat:@"%d 語を登録しました。", res.first] info:bad];
                  });
              }];
}

- (void)exportWords {
    NSSavePanel* p = [NSSavePanel savePanel];
    const DictScope s = [self scope];
    p.nameFieldStringValue = s.kind == DictScope::Pack ? [ns(s.name) stringByAppendingString:@".txt"] : @"shunti-ime-dict.txt";
    p.allowedContentTypes = @[ UTTypePlainText, UTTypeCommaSeparatedText ];
    NSPopUpButton* format = [[NSPopUpButton alloc] init];
    [format addItemsWithTitles:@[ @"Google 日本語入力 / Mozc", @"MS-IME", @"CSV" ]];
    NSStackView* box = row(@[ [NSTextField labelWithString:@"形式:"], format ]);
    box.edgeInsets = NSEdgeInsetsMake(8, 16, 8, 16);
    box.frame = NSMakeRect(0, 0, box.fittingSize.width, box.fittingSize.height);
    p.accessoryView = box;
    [p beginSheetModalForWindow:_window
              completionHandler:^(NSModalResponse r) {
                  if (r != NSModalResponseOK) return;
                  static const UserDict::Format FORMATS[] = {UserDict::Format::Mozc, UserDict::Format::MsIme, UserDict::Format::Csv};
                  // 見ている所だけを書き出す (すべて・追加の辞書を見ているときは全部。追加の辞書の語は入らない)
                  const std::string* only = s.kind == DictScope::Loose || s.kind == DictScope::Pack ? &s.name : nullptr;
                  const bool ok = write_file_atomic(p.URL.fileSystemRepresentation, self->dict_->export_bytes(FORMATS[format.indexOfSelectedItem], only));
                  if (!ok) dispatch_async(dispatch_get_main_queue(), ^{ [self alert:@"書き出せませんでした。" info:@"書き出し先を確認してください。"]; });
              }];
}

// ---------------------------------------------------------------- 学習

- (NSView*)learnView {
    __weak ShuntiSettingsController* weak = self;
    NSPopUpButton* span = [[NSPopUpButton alloc] init];
    [span addItemsWithTitles:@[ @"10 分", @"1 時間", @"24 時間", @"7 日", @"30 日" ]];
    static const long long SECONDS[] = {600, 3600, 86400, 7 * 86400, 30 * 86400};
    NSButton* recent = [self button:@"元に戻す" action:[weak, span] {
        ShuntiSettingsController* me = weak;
        if (!me) return;
        const long long now = std::chrono::duration_cast<std::chrono::seconds>(std::chrono::system_clock::now().time_since_epoch()).count();
        const int n = forget_recent(me->dir_, now - SECONDS[span.indexOfSelectedItem]);
        [me alert:n ? [NSString stringWithFormat:@"%d 件の学習を元に戻しました。", n] : @"この期間の学習はありません。" info:@""];
    }];
    NSButton* all = [self button:@"学習をリセット…" action:[weak] {
        [weak confirm:@"学習を全部消しますか？"
                 info:@"覚えた変換、書き方の記録、文の流れが全部消え、元に戻せません。ユーザー辞書と AI学習は残ります。"
               button:@"消す"
                 then:^{
                     ShuntiSettingsController* me = weak;
                     if (me) forget_all(me->dir_);
                 }];
    }];
    NSButton* ai = [self button:@"AI学習をリセット…" action:[weak] {
        [weak confirm:@"AI学習で育てた中身を消しますか？"
                 info:@"元に戻せません。"
               button:@"消す"
                 then:^{
                     ShuntiSettingsController* me = weak;
                     if (me) forget_ai_learn(me->dir_);
                 }];
    }];
    NSButton* folder = [self button:@"保存先のフォルダを開く" action:[weak] {
        ShuntiSettingsController* me = weak;
        if (me) [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:ns(me->dir_.string())]];
    }];
    NSString* v = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    return column(@[
        column(@[ [self check:@"学習を一時的に止める" value:&s_.private_mode],
                  [self check:@"未知語を覚える" value:&s_.learn_unknown_words],
                  [self check:@"読みを推し量って覚える" value:&s_.infer_readings],
                  note(@"辞書に無い語を、断片から組み立てて何度か確定すると覚えます。推し量った読みは、覚える前に候補の窓で確かめます。覚えた語はユーザー辞書の「未知語」パックに入ります。"),
                  [self check:@"AI学習を使う" value:&s_.ai_learn],
                  note(@"AI学習は、確定した文からこの Mac の中で変換を育てます。学習した内容を外に送ることはありません。") ], 7),
        row(@[ [NSTextField labelWithString:@"最近の学習を取り消す:"], span, recent ]),
        row(@[ all, ai ]),
        folder,
        note([NSString stringWithFormat:@"shunti IME (Mac 版) %@", v]),
    ], 18);
}

@end
