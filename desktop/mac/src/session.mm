#include "session.h"

#import <Carbon/Carbon.h>

#include <algorithm>

#include "cand_panel.h"
#include "core.h"

namespace shunti {
namespace mac {

namespace {

NSString* ns(const u16& s) {
    return [NSString stringWithCharacters:reinterpret_cast<const unichar*>(s.data()) length:s.size()];
}

u16 to_u16(NSString* s) {
    u16 out(s.length, u'\0');
    if (!out.empty()) [s getCharacters:reinterpret_cast<unichar*>(out.data()) range:NSMakeRange(0, out.size())];
    return out;
}

char16_t single_char(NSString* s) { return s.length == 1 ? char16_t([s characterAtIndex:0]) : u'\0'; }

const NSRange kNone = {NSNotFound, NSNotFound};   // 入力中の文字 (無ければ選んでいる文字かカーソルの所) を置き換える
constexpr int64_t kLayoutPollMs = 8;              // キー配列: 離したキーと時間切れを調べる間隔
constexpr int64_t kLiveWaitMs = 200;              // ライブ変換の「遅延」: 最後の打鍵からこの時間だけ打たなければ変換する
uint64_t now_ms() { return uint64_t(NSProcessInfo.processInfo.systemUptime * 1000); }   // NSEvent の timestamp と同じ時計
bool g_japanese = true;                           // 最後に選んだ入力の種類 (新しい入力欄の初めの値)

}  // namespace

Session::Session()
    : composer_(core().conv.ok() ? &core().conv : nullptr, &core().learning, &core().dict, user_dir() / "unknown_words.json"), japanese_(g_japanese) {
    Core& c = core();
    composer_.flow = &c.flow;
    composer_.set_style_log(&c.style);
    composer_.set_rephrase(&c.synonyms, &c.proof);
    composer_.set_context_provider([this] { return left_; });
    c.apply(composer_);
    key_held = [](uint16_t code) { return bool(CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, code)); };
}

Session::~Session() { hide_panel(); }

void Session::activate() {
    layout_.reset();
    composer_.reset_history();
    last_rect_ = NSZeroRect;
}

NSString* Session::composed() const { return ns(composer_.view().text); }

void Session::hide_panel() { CandPanel::shared().hide(this); }

void Session::set_japanese(bool on, Client client) {
    g_japanese = on;
    if (japanese_ == on) return;
    if (!on) finish(client);
    japanese_ = on;
}

void Session::switch_mode(bool on, Client client) {
    if (!on && to_ascii) {
        finish(client);   // 切り替える前に、入力中の文字を確定する
        if (to_ascii()) return;   // 戻ってきたときは、ひらがなのまま
    }
    set_japanese(on, client);
    [client selectInputMode:on ? @"com.apple.inputmethod.Japanese" : @"com.apple.inputmethod.Roman"];   // メニューの表示も合わせる
}

void Session::prepare() {
    core().refresh_settings();
    core().apply(composer_);
    const bool changed = layout_.configure(core().settings.get(), user_dir(), layouts_dir());
    if (changed || romaji_version_ != core().romaji_version()) {   // 元の表 → 配列の綴り (AZIK など) → 自分で足した綴り の順に重ねる
        romaji_version_ = core().romaji_version();
        composer_.reset_romaji();
        const Layout& l = layout_.layout();
        if (l.loaded() && l.kind() == Layout::Kind::Romaji) {
            composer_.set_romaji_extended(true);
            if (l.romaji_base_empty()) composer_.clear_romaji_table();
            for (const auto& [k, v] : l.romaji_pairs()) composer_.add_romaji(k, v);
        }
        for (const auto& [k, v] : core().romaji()) composer_.add_romaji(k, v);
    }
    composer_.options.secure_field = IsSecureEventInputEnabled();   // パスワードの欄など: 打った文を残さない
}

bool Session::key(NSEvent* event, Client client) {
    if (event.type == NSEventTypeKeyUp) {
        LayoutInput::Outs outs;
        const bool taken = layout_.up(event.keyCode, uint64_t(event.timestamp * 1000), outs);
        layout_apply(outs, client);
        return taken;
    }
    if (event.type != NSEventTypeKeyDown) return false;
    const NSEventModifierFlags f = event.modifierFlags;
    RawKey k;
    k.code = event.keyCode;
    k.ch = single_char(event.characters);
    k.plain = single_char(event.charactersIgnoringModifiers);
    k.shift = f & NSEventModifierFlagShift;
    k.ctrl = f & NSEventModifierFlagControl;
    k.option = f & NSEventModifierFlagOption;
    k.command = f & NSEventModifierFlagCommand;
    if (japanese_ && !k.command) {
        if (!composer_.composing() && !layout_.busy()) prepare();
        const uint64_t t = uint64_t(event.timestamp * 1000);
        client_ = client;
        LayoutInput::Outs outs = layout_.poll(t, key_held);   // このキーの前に離したキーを先に
        const bool taken = !k.ctrl && !k.option && layout_.down(k.code, k.shift, event.isARepeat, t, outs);
        if (!taken) {   // 配列の外のキー (Enter など): 待っているものを先に決める
            const auto rest = layout_.flush(t);
            outs.insert(outs.end(), rest.begin(), rest.end());
        }
        layout_apply(outs, client);
        arm_layout();
        if (taken) return true;
    }
    KeyEvent ev;
    const Action a = classify(k, composer_.composing(), ev);
    if (a == Action::ToJapanese || a == Action::ToRoman) {
        switch_mode(a == Action::ToJapanese, client);
        return true;
    }
    if (!japanese_) return false;
    switch (a) {
        case Action::Pass: return false;
        case Action::Swallow: return true;
        case Action::CommitAndPass: finish(client); return false;
        default: break;
    }

    if (a == Action::Undo) return undo(client);
    if (a == Action::Reconvert) return reconvert(client);
    if (!composer_.will_handle(ev)) {
        if (composer_.composing()) return true;   // アプリに渡すと、入力中の文字の外のカーソルが動く
        if (ev.key == Key::Escape && panel_notice_) {   // 新語追加の確認を閉じる
            answer_notice(1);
            return true;
        }
        if (ev.key != Key::Char) {                // 何も打っていないときの Backspace・Enter・矢印: 文の流れに知らせる
            const bool had = !composer_.view().post.empty();
            composer_.passthrough(ev);
            if (had) apply(client);
        }
        return false;
    }
    if (!composer_.composing()) left_ = composer_.options.secure_field ? u16() : left_context(client, client.selectedRange.location);
    composer_.press(ev);
    if (!core().keep && composer_.calibrated()) core().keep = composer_.keep();
    apply(client);
    arm_live_wait();
    return true;
}

// 配列で決まった字・打鍵を入れる。英字の配列は英字としてローマ字へ、かなの配列はかなのまま (Windows・Linux 版と同じ)
void Session::layout_apply(const LayoutInput::Outs& outs, Client client) {
    if (outs.empty() || !client) return;
    const Layout::Kind kind = layout_.layout().kind();
    const bool letters = kind == Layout::Kind::Letters || kind == Layout::Kind::Romaji;
    for (const auto& o : outs) {
        if (!composer_.composing()) {
            apply(client);   // 前の字で確定した分を入れてから、左の文を読む
            left_ = composer_.options.secure_field ? u16() : left_context(client, client.selectedRange.location);
        }
        if (!o.text.empty() && !letters) {
            if (!composer_.view().notice.empty()) composer_.cancel_inferred();   // 打ち始めたら、新語追加の確認は閉じる (press と同じ)
            composer_.type_kana(o.text);
            continue;
        }
        KeyEvent ev;
        for (char16_t c : o.text) {
            ev.ch = c;
            composer_.press(ev);
        }
        if (!o.text.empty()) continue;
        if (o.key == "bs") ev.key = Key::Backspace;
        else if (o.key == "enter") ev.key = Key::Enter;
        else if (o.key == "left") ev.key = Key::Left;
        else if (o.key == "right") ev.key = Key::Right;
        else if (o.key == "space") ev.key = Key::Space;
        else {
            if (o.key == "henkan" || o.key == "muhenkan") switch_mode(o.key == "henkan", client);   // かな・英数キーだけを押した
            continue;
        }
        if (composer_.will_handle(ev)) {
            composer_.press(ev);
            continue;
        }
        // 何も打っていないとき: IME からアプリへキーは送れないので、同じ結果になる文字の操作にする (矢印は代わりが無い)
        composer_.passthrough(ev);
        const NSRange sel = client.selectedRange;
        if (ev.key == Key::Enter) {
            [client insertText:@"\n" replacementRange:kNone];
        } else if (ev.key == Key::Backspace && sel.location != NSNotFound && (sel.length || sel.location)) {
            NSRange r = sel;
            if (!r.length) {   // 絵文字などの途中で切らない
                const u16 left = left_context(client, sel.location);
                NSString* s = ns(left);
                const NSUInteger n = s.length ? [s rangeOfComposedCharacterSequenceAtIndex:s.length - 1].length : 1;
                r = NSMakeRange(sel.location - n, n);
            }
            [client insertText:@"" replacementRange:r];
        }
    }
    if (!core().keep && composer_.calibrated()) core().keep = composer_.keep();
    apply(client);
    arm_live_wait();
}

// キー配列のキーを押している間、離したか・待つ時間が過ぎたかを調べ続ける (layout_input.h)
void Session::arm_layout() {
    if (*layout_timer_ || !layout_.busy()) return;
    *layout_timer_ = true;
    std::weak_ptr<bool> alive = layout_timer_;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kLayoutPollMs * int64_t(NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        auto p = alive.lock();
        if (!p) return;   // 入力欄ごと無くなった
        *p = false;
        layout_apply(layout_.poll(now_ms(), key_held), client_);
        arm_layout();
    });
}

void Session::answer_notice(int button) {
    if (button == 0) composer_.confirm_inferred();
    else composer_.cancel_inferred();
    if (client_) apply(client_);
}

// 打つ手が止まったら、待っていたライブ変換をする
void Session::arm_live_wait() {
    const int n = ++*live_wait_;
    if (!composer_.live_waiting()) return;
    std::weak_ptr<int> alive = live_wait_;   // 待つ間に入力欄ごと無くなることがある
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kLiveWaitMs * int64_t(NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        auto p = alive.lock();
        if (p && *p == n && client_ && composer_.flush_live()) apply(client_);
    });
}

// 確定の取り消し: カーソルの直前が、確定したばかりの文のままのときだけ、読みに戻して変換し直す
bool Session::undo(Client client) {
    const u16 text = composer_.undoable().first;
    const NSRange sel = client.selectedRange;
    if (text.empty() || sel.location == NSNotFound || sel.length != 0 || sel.location < text.size()) return false;
    const NSRange r = NSMakeRange(sel.location - text.size(), text.size());
    if (to_u16([client attributedSubstringFromRange:r].string ?: @"") != text) return false;
    left_ = left_context(client, r.location);
    if (!composer_.undo_commit()) return false;
    apply(client, r);
    return true;
}

// 選んでいる文字を読みに戻して変換し直す。読みが分からない (ほかで入れた漢字) ときは何もしない
bool Session::reconvert(Client client) {
    const NSRange sel = client.selectedRange;
    if (sel.location == NSNotFound || sel.length == 0 || sel.length > 256) return false;
    const u16 text = to_u16([client attributedSubstringFromRange:sel].string ?: @"");
    const u16 reading = text.size() == sel.length ? composer_.reading_of(text) : u16();
    if (reading.empty()) return false;
    left_ = left_context(client, sel.location);
    if (!composer_.start_reconvert(reading, text)) return false;
    apply(client, sel);
    return true;
}

void Session::finish(Client client) {
    if (applying_) return;
    layout_apply(layout_.flush(now_ms()), client);
    if (composer_.composing()) {
        composer_.finish();
        apply(client);
    }
    hide_panel();
}

void Session::click(int index, void (Composer::*select)(int)) {
    Client client = client_;
    if (!client) return;
    (composer_.*select)(index);
    apply(client);
}

u16 Session::left_context(Client client, NSUInteger at) const {
    if (at == NSNotFound || at == 0) return {};
    const NSUInteger n = std::min<NSUInteger>(at, CTX_LIMIT);
    NSAttributedString* s = [client attributedSubstringFromRange:NSMakeRange(at - n, n)];
    return s ? to_u16(s.string) : u16();
}

void Session::apply(Client client, NSRange replace) {
    applying_ = true;
    client_ = client;
    const u16 commit = composer_.take_commit();
    if (!commit.empty()) {
        [client insertText:ns(commit) replacementRange:kNone];
        marked_ = false;
    }
    const View& v = composer_.view();
    if (!v.text.empty()) {
        NSMutableAttributedString* t = [[NSMutableAttributedString alloc] initWithString:ns(v.text)];
        const int n = int(v.text.size());
        int clause = 0;
        auto put = [&](int start, int end, bool focused) {
            start = std::clamp(start, 0, n);
            end = std::clamp(end, start, n);
            if (end == start) return;
            [t addAttributes:@{
                NSUnderlineStyleAttributeName : @(focused ? NSUnderlineStyleThick : NSUnderlineStyleSingle),
                NSMarkedClauseSegmentAttributeName : @(clause++),
            }
                       range:NSMakeRange(NSUInteger(start), NSUInteger(end - start))];
        };
        int pos = 0;
        for (const Span& s : v.spans) {   // 選んでいる文節は太い下線、ほかは細い下線
            put(pos, s.start, false);
            put(s.start, s.start + s.len, s.kind == SpanKind::Focused);
            pos = s.start + s.len;
        }
        put(pos, n, false);
        [client setMarkedText:t selectionRange:NSMakeRange(NSUInteger(std::clamp(v.caret, 0, n)), 0) replacementRange:replace];
        marked_ = true;
    } else if (marked_) {
        [client setMarkedText:@"" selectionRange:NSMakeRange(0, 0) replacementRange:kNone];
        marked_ = false;
    }
    update_panel(client);
    applying_ = false;
}

// 入力中の文字の index 番目の字の、画面上の四角。取れなければ、最後に取れた位置 → マウスの所
NSRect Session::line_rect(Client client, int index) {
    for (int i : {index, 0}) {
        NSRect r = NSZeroRect;
        [client attributesForCharacterIndex:NSUInteger(i) lineHeightRectangle:&r];
        if (r.size.height > 0 && (r.origin.x != 0 || r.origin.y != 0)) return last_rect_ = r;
        if (index == 0) break;
    }
    if (last_rect_.size.height > 0) return last_rect_;
    const NSPoint m = NSEvent.mouseLocation;
    return NSMakeRect(m.x, m.y - 10, 1, 20);
}

void Session::update_panel(Client client) {
    const View& v = composer_.view();
    PanelContent c;
    c.page_size = Composer::PAGE;
    void (Composer::*head_select)(int) = &Composer::select_suggestion;
    panel_notice_ = v.text.empty() && !v.notice.empty();
    if (panel_notice_) {
        c.notice = v.notice;   // 推し量った読みを覚えるかの確認 (次の打鍵で消える)
    } else if (v.text.empty()) {
        c.head = v.post;   // 確定した後の、文の流れの続き
        c.head_label = @"続き Tab";
        head_select = &Composer::select_post;
    } else {
        c.head = v.sugg;
        c.head_sel = v.sugg_sel;
        c.head_label = @"提案 Shift+↓";
        if (v.cand_open) {
            c.cands = v.cands;
            c.notes = v.cand_notes;
            c.sel = v.cand_sel;
            c.notes.resize(c.cands.size());
            for (size_t i = 0; i < c.notes.size() && i < v.cand_inferred.size(); i++)
                if (v.cand_inferred[i]) c.notes[i] += c.notes[i].empty() ? u"推測" : u"・推測";
        }
        // ライブ変換で漢字になっているとき、打った読み
        if (composer_.options.live_display && !composer_.converting() && v.typed != v.text && core().settings.get().typed_strip) c.strip = v.typed;
    }
    if (c.head.empty() && !v.tree.empty()) {   // 変換中: 文節の強さ・つながりと候補を木で見せる
        c.tree.nodes = v.tree;
        c.tree.rs = v.tree_rs;
        c.tree.re = v.tree_re;
        c.tree.cands = c.cands;
        c.tree.notes = c.notes;
        c.tree.scores = v.cand_scores;
        c.tree.sel = c.sel;
        c.tree.short_n = v.cand_short;
        c.tree.fork = v.cand_fork;
        c.tree.page_size = c.page_size;
    }
    if (c.cands.empty() && c.head.empty() && c.tree.nodes.empty() && c.strip.empty() && c.notice.empty()) {
        hide_panel();
        return;
    }
    const NSInteger level = std::max<NSInteger>(NSPopUpMenuWindowLevel, NSInteger(client.windowLevel) + 1);
    CandPanel::shared().show(this, c, line_rect(client, v.text.empty() || !c.tree.nodes.empty() ? 0 : v.anchor), level,
                             [this](int i) { click(i, &Composer::select_candidate); },
                             [this, head_select](int i) { click(i, head_select); }, [this](int i) { answer_notice(i); });
}

}  // namespace mac
}  // namespace shunti
