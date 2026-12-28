#include "cand_panel.h"

#include <algorithm>
#include <cmath>

using shunti::u16;
using namespace shunti::mac;

static NSString* ns(const u16& s) {
    return [NSString stringWithCharacters:reinterpret_cast<const unichar*>(s.data()) length:s.size()];
}

namespace {
constexpr CGFloat kPad = 5, kRowPad = 3, kNumWidth = 20, kNoteGap = 14, kSide = 8, kMaxWidth = 640;
enum class RowKind { Cand, Head, Button };
struct Row { NSRect rect; int index; RowKind kind; };
NSString* const kButtons[] = {@"追加", @"キャンセル"};   // 新語追加の確認
}  // namespace

@interface ShuntiCandView : NSView {
@public
    PanelContent content_;
    std::function<void(int)> on_cand_, on_head_, on_notice_;
    std::vector<Row> rows_;
    NSRect label_rect_, foot_rect_, strip_rect_, notice_rect_;
    TreeLayout tree_;       // 候補の木を出しているとき
    CGFloat scroll_;        // 木が画面より広いとき、左に隠す幅
}
- (NSSize)relayout;
@end

@implementation ShuntiCandView

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent*)event { return YES; }

static NSFont* main_font() { return [NSFont systemFontOfSize:15]; }
static NSFont* small_font() { return [NSFont systemFontOfSize:11]; }

static NSDictionary* attrs(NSFont* font, NSColor* color) {
    NSMutableParagraphStyle* p = [[NSMutableParagraphStyle alloc] init];
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    return @{NSFontAttributeName : font, NSForegroundColorAttributeName : color, NSParagraphStyleAttributeName : p};
}

static CGFloat text_width(NSString* s, NSFont* f) { return std::ceil([s sizeWithAttributes:@{NSFontAttributeName : f}].width); }

- (int)firstOnPage {
    const int page = std::max(1, content_.page_size);
    return content_.sel > 0 ? content_.sel / page * page : 0;
}

- (NSString*)note:(int)i { return size_t(i) < content_.notes.size() ? ns(content_.notes[size_t(i)]) : @""; }

- (NSString*)footText {
    const int n = int(content_.cands.size());
    if (n <= std::max(1, content_.page_size)) return @"";
    return content_.sel >= 0 ? [NSString stringWithFormat:@"%d / %d", content_.sel + 1, n] : [NSString stringWithFormat:@"%d", n];
}

static NSFont* tree_font(TreeFont f) {
    return f == TreeFont::Big     ? [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold]
           : f == TreeFont::Small ? [NSFont systemFontOfSize:12]
                                  : [NSFont systemFontOfSize:9];
}

static NSSize tree_text_size(const u16& t, TreeFont f) {
    const NSSize z = [ns(t) sizeWithAttributes:@{NSFontAttributeName : tree_font(f)}];
    return NSMakeSize(std::ceil(z.width), std::ceil(z.height));
}

- (BOOL)isTree { return !content_.tree.nodes.empty(); }

// 新語追加の確認: 見出し・本文・ボタン
- (NSSize)relayoutNotice {
    const CGFloat small_h = std::ceil(small_font().ascender - small_font().descender) + 4;
    const CGFloat text_h = std::ceil(main_font().ascender - main_font().descender) + 6;
    CGFloat buttons = 0;
    for (NSString* b : kButtons) buttons += text_width(b, small_font()) + 24 + (buttons > 0 ? 6 : 0);
    const CGFloat w = std::min(kMaxWidth, std::max(text_width(ns(content_.notice), main_font()), buttons) + kSide * 2);
    CGFloat y = kPad + 2;
    label_rect_ = NSMakeRect(kPad + kSide, y, w - kSide * 2, small_h);
    y += small_h;
    notice_rect_ = NSMakeRect(kPad + kSide, y, w - kSide * 2 + 1, text_h);
    y += text_h + 4;
    CGFloat x = kPad + kSide;
    for (int i = 0; i < 2; i++) {
        const CGFloat bw = text_width(kButtons[i], small_font()) + 24;
        rows_.push_back({NSMakeRect(x, y, bw, small_h + 4), i, RowKind::Button});
        x += bw + 6;
    }
    return NSMakeSize(w + kPad * 2, y + small_h + 4 + kPad + 3);
}

- (void)drawNotice {
    [@"新語追加" drawInRect:label_rect_ withAttributes:attrs(small_font(), NSColor.secondaryLabelColor)];
    [ns(content_.notice) drawInRect:notice_rect_ withAttributes:attrs(main_font(), NSColor.labelColor)];
    for (const Row& r : rows_) {
        const bool main = r.index == 0;
        [(main ? NSColor.controlAccentColor : NSColor.quaternaryLabelColor) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:r.rect xRadius:5 yRadius:5] fill];
        NSDictionary* a = attrs(small_font(), main ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor);
        const NSSize z = [kButtons[r.index] sizeWithAttributes:a];
        [kButtons[r.index] drawAtPoint:NSMakePoint(NSMidX(r.rect) - z.width / 2, NSMidY(r.rect) - z.height / 2) withAttributes:a];
    }
}

- (NSSize)relayout {
    rows_.clear();
    tree_ = TreeLayout();
    scroll_ = 0;
    if ([self isTree]) {
        tree_ = layout_tree(content_.tree, [](const u16& t, TreeFont f) {
            const NSSize z = tree_text_size(t, f);
            return std::make_pair(float(z.width), float(z.height));
        });
        return NSMakeSize(tree_.w, tree_.h);
    }
    label_rect_ = foot_rect_ = strip_rect_ = notice_rect_ = NSZeroRect;
    if (!content_.notice.empty()) return [self relayoutNotice];
    const CGFloat row_h = std::ceil(main_font().ascender - main_font().descender) + kRowPad * 2 + 2;
    const CGFloat small_h = std::ceil(small_font().ascender - small_font().descender) + 4;
    const int first = [self firstOnPage];
    const int last = std::min(int(content_.cands.size()), first + std::max(1, content_.page_size));
    CGFloat w = 60;
    if (!content_.strip.empty()) w = std::max(w, text_width(ns(content_.strip), small_font()) + kSide * 2);
    for (auto& h : content_.head) w = std::max(w, text_width(ns(h), main_font()) + kSide * 2);
    if (!content_.head.empty() && content_.head_label) w = std::max(w, text_width(content_.head_label, small_font()) + kSide * 2);
    for (int i = first; i < last; i++) {
        NSString* note = [self note:i];
        CGFloat x = kNumWidth + text_width(ns(content_.cands[size_t(i)]), main_font()) + kSide * 2;
        if (note.length) x += kNoteGap + text_width(note, small_font());
        w = std::max(w, x);
    }
    w = std::min(w, kMaxWidth);
    CGFloat y = kPad;
    if (!content_.strip.empty()) {
        strip_rect_ = NSMakeRect(kPad + kSide, y, w - kSide * 2 + 1, small_h);
        y += small_h;
    }
    if (!content_.head.empty()) {
        if (content_.head_label) {
            label_rect_ = NSMakeRect(kPad + kSide, y, w - kSide * 2, small_h);
            y += small_h;
        }
        for (size_t i = 0; i < content_.head.size(); i++, y += row_h) rows_.push_back({NSMakeRect(kPad, y, w, row_h), int(i), RowKind::Head});
        if (last > first) y += 5;   // 区切りの線の分
    }
    for (int i = first; i < last; i++, y += row_h) rows_.push_back({NSMakeRect(kPad, y, w, row_h), i, RowKind::Cand});
    if ([self footText].length) {
        foot_rect_ = NSMakeRect(kPad + kSide, y + 1, w - kSide * 2, small_h);
        y += small_h + 1;
    }
    return NSMakeSize(w + kPad * 2, y + kPad);
}

static NSColor* rgb(TreeColor c, CGFloat a = 1) { return [NSColor colorWithSRGBRed:c.r / 255.0 green:c.g / 255.0 blue:c.b / 255.0 alpha:a]; }

// 字を四角の中央の高さに。x = 左
static void tree_text(const u16& t, TreeFont f, CGFloat x, CGFloat mid_y, NSColor* color) {
    [ns(t) drawAtPoint:NSMakePoint(x, mid_y - tree_text_size(t, f).height / 2)
        withAttributes:@{NSFontAttributeName : tree_font(f), NSForegroundColorAttributeName : color}];
}

- (void)drawTree {
    const bool dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
        isEqualToString:NSAppearanceNameDarkAqua];
    const TreeColor back = dark ? TreeColor{0x2A, 0x2A, 0x2A} : TreeColor{0xFB, 0xFB, 0xFC};   // Windows 版と同じ色
    const TreeColor sub = dark ? TreeColor{0x9A, 0x9A, 0xA0} : TreeColor{0x7A, 0x7F, 0x87};
    const TreeColor outline = dark ? TreeColor{255, 255, 255} : TreeColor{11, 42, 107};
    const TreeColor blue = strength_color(1);

    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform* move = [NSAffineTransform transform];
    [move translateXBy:-scroll_ yBy:0];
    [move concat];
    // 文節どうしの線: 色と太さ = 前の語との結びつき
    for (const TreeLine& l : tree_.lines) {
        NSBezierPath* p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(l.x1, l.y1)];
        [p lineToPoint:NSMakePoint(l.x2, l.y2)];
        p.lineWidth = 0.8 + 2.4 * l.s;
        p.lineCapStyle = NSLineCapStyleRound;
        [rgb(mix(back, strength_color(l.s), 0.45f + 0.55f * l.s)) setStroke];
        [p stroke];
    }
    const auto dot = [](CGFloat x, CGFloat y, CGFloat r) {
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - r, y - r, 2 * r, 2 * r)] fill];
    };
    [rgb(mix(back, blue, 0.9f)) setFill];
    dot(tree_.dot.first, tree_.dot.second, 2.8);
    // 本線から候補への配線: 選んでいる候補だけ色を付ける
    for (const TreeWire& w : tree_.wires) {
        NSBezierPath* p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(w.pts[0].first, w.pts[0].second)];
        for (size_t i = 1; i < w.pts.size(); i++) [p lineToPoint:NSMakePoint(w.pts[i].first, w.pts[i].second)];
        p.lineWidth = w.on ? 1.2 + 1.6 * w.s : 1;
        p.lineCapStyle = NSLineCapStyleRound;
        p.lineJoinStyle = NSLineJoinStyleRound;
        [(w.on ? rgb(strength_color(w.s)) : rgb(sub, 0.6)) setStroke];
        [p stroke];
        if (!w.on) continue;
        [rgb(mix(back, blue, 0.85f)) setFill];
        dot(w.pts[0].first, w.pts[0].second, 4);
        [rgb(back) setFill];
        dot(w.pts[0].first, w.pts[0].second, 1.8);
    }
    for (const TreeLine& l : tree_.seps) {
        [rgb(sub, 0.5) setFill];
        NSRectFillUsingOperation(NSMakeRect(l.x1, l.y1, l.x2 - l.x1, 1), NSCompositingOperationSourceOver);
    }
    for (const TreeCard& c : tree_.cards) {
        const TreeColor fill = card_color(c, back);
        NSBezierPath* p = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(c.r.x, c.r.y, c.r.w, c.r.h) xRadius:4 yRadius:4];
        [rgb(fill) setFill];
        [p fill];
        if (c.dashed && !c.sel) {   // 別の区切りの文
            const CGFloat dash[] = {3, 2};
            [p setLineDash:dash count:2 phase:0];
            p.lineWidth = 1;
            [rgb(mix(back, blue, 0.7f)) setStroke];
            [p stroke];
        }
        if (c.sel) {
            p.lineWidth = 1.6;
            [rgb(outline) setStroke];
            [p stroke];
        }
        const TreeFont f = c.kind == TreeCard::Chip ? TreeFont::Big : TreeFont::Small;
        const CGFloat tw = tree_text_size(c.text, f).width, gw = c.tag.empty() ? 0 : tree_text_size(c.tag, TreeFont::Tiny).width + 4;
        const CGFloat x = c.r.mid_x() - (tw + gw) / 2;
        tree_text(c.text, f, x, c.r.mid_y(), rgb(ink_on(fill)));
        if (gw > 0) tree_text(c.tag, TreeFont::Tiny, x + tw + 4, c.r.mid_y() + 1, rgb(ink_on(fill)));
    }
    // 案内の字: 窓に背景が無いので、地の色を敷いて読めるように
    for (const TreeHint& h : tree_.hints) {
        const NSSize z = tree_text_size(h.text, TreeFont::Tiny);
        [rgb(back, 0.92) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(h.cx - z.width / 2 - 4, h.y, z.width + 8, z.height) xRadius:4 yRadius:4] fill];
        tree_text(h.text, TreeFont::Tiny, h.cx - z.width / 2, h.y + z.height / 2, rgb(sub));
    }
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawRect:(NSRect)dirty {
    if ([self isTree]) {
        [self drawTree];
        return;
    }
    NSBezierPath* bg = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:8 yRadius:8];
    [NSColor.windowBackgroundColor setFill];
    [bg fill];
    [NSColor.separatorColor setStroke];
    [bg stroke];
    if (!content_.notice.empty()) {
        [self drawNotice];
        return;
    }
    if (!NSIsEmptyRect(strip_rect_)) {
        NSMutableDictionary* a = [attrs(small_font(), NSColor.secondaryLabelColor) mutableCopy];
        NSMutableParagraphStyle* p = [[NSMutableParagraphStyle alloc] init];
        p.lineBreakMode = NSLineBreakByTruncatingHead;   // 長ければ、打っている末尾のほうを見せる
        a[NSParagraphStyleAttributeName] = p;
        [ns(content_.strip) drawInRect:strip_rect_ withAttributes:a];
    }
    if (!NSIsEmptyRect(label_rect_)) [content_.head_label drawInRect:label_rect_ withAttributes:attrs(small_font(), NSColor.secondaryLabelColor)];
    const int first = [self firstOnPage];
    bool prev_head = false;
    for (const Row& r : rows_) {
        const bool head = r.kind == RowKind::Head;
        if (prev_head && !head) {
            [NSColor.separatorColor setFill];
            NSRectFillUsingOperation(NSMakeRect(kPad, r.rect.origin.y - 3, r.rect.size.width, 1), NSCompositingOperationSourceOver);
        }
        prev_head = head;
        const bool sel = r.index == (head ? content_.head_sel : content_.sel);
        if (sel) {
            [NSColor.selectedContentBackgroundColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:r.rect xRadius:5 yRadius:5] fill];
        }
        NSColor* fg = sel ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor;
        NSColor* dim = sel ? NSColor.alternateSelectedControlTextColor : NSColor.secondaryLabelColor;
        NSRect t = NSInsetRect(r.rect, kSide, kRowPad);
        const CGFloat small_y = r.rect.origin.y + (r.rect.size.height - (small_font().ascender - small_font().descender)) / 2;
        if (!head) {
            [[NSString stringWithFormat:@"%d", r.index - first + 1] drawAtPoint:NSMakePoint(t.origin.x, small_y)
                                                                 withAttributes:attrs(small_font(), dim)];
            t.origin.x += kNumWidth;
            t.size.width -= kNumWidth;
            NSString* note = [self note:r.index];
            if (note.length) {
                const CGFloat nw = text_width(note, small_font());
                [note drawAtPoint:NSMakePoint(NSMaxX(t) - nw, small_y) withAttributes:attrs(small_font(), dim)];
                t.size.width -= nw + kNoteGap;
            }
        }
        t.size.width += 1;   // 幅の丸めで末尾が … にならないように
        [ns(head ? content_.head[size_t(r.index)] : content_.cands[size_t(r.index)]) drawInRect:t withAttributes:attrs(main_font(), fg)];
    }
    if (!NSIsEmptyRect(foot_rect_)) [[self footText] drawInRect:foot_rect_ withAttributes:attrs(small_font(), NSColor.secondaryLabelColor)];
}

- (void)mouseUp:(NSEvent*)event {
    const NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if ([self isTree]) {
        const int i = tree_.hit(float(p.x + scroll_), float(p.y));
        auto f = on_cand_;
        if (i >= 0 && f) f(i);
        return;
    }
    for (const Row& r : rows_) {
        if (!NSPointInRect(p, r.rect)) continue;
        const int index = r.index;   // 呼んだ先で窓の中身が変わるので、写してから呼ぶ
        auto f = r.kind == RowKind::Head ? on_head_ : r.kind == RowKind::Button ? on_notice_ : on_cand_;
        if (f) f(index);
        return;
    }
}

@end

namespace shunti {
namespace mac {

CandPanel& CandPanel::shared() {
    static CandPanel* p = new CandPanel();
    return *p;
}

CandPanel::CandPanel() {
    panel_ = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered
                                            defer:YES];
    panel_.opaque = NO;
    panel_.backgroundColor = NSColor.clearColor;
    panel_.hasShadow = YES;
    panel_.hidesOnDeactivate = NO;
    panel_.releasedWhenClosed = NO;
    panel_.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                NSWindowCollectionBehaviorIgnoresCycle;
    panel_.contentView = [[ShuntiCandView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
}

NSView* CandPanel::view() const { return panel_.contentView; }
bool CandPanel::visible() const { return panel_.visible; }

void CandPanel::set_theme(const std::string& theme) {
    panel_.appearance = theme == "light"  ? [NSAppearance appearanceNamed:NSAppearanceNameAqua]
                        : theme == "dark" ? [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]
                                          : nil;
}

void CandPanel::show(const void* owner, const PanelContent& c, NSRect line, NSInteger level, std::function<void(int)> on_cand,
                     std::function<void(int)> on_head, std::function<void(int)> on_notice) {
    owner_ = owner;
    ShuntiCandView* v = static_cast<ShuntiCandView*>(panel_.contentView);
    v->content_ = c;
    v->on_cand_ = std::move(on_cand);
    v->on_head_ = std::move(on_head);
    v->on_notice_ = std::move(on_notice);
    NSSize size = [v relayout];
    const bool tree = [v isTree];

    // 入力中の字がある画面 (無ければ主画面) の中に収める。下に入らなければ字の上に出す
    NSScreen* screen = NSScreen.mainScreen;
    const NSPoint at = NSMakePoint(NSMinX(line), NSMidY(line));
    for (NSScreen* s in NSScreen.screens)
        if (NSPointInRect(at, s.frame)) { screen = s; break; }
    const NSRect area = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1280, 800);
    CGFloat left = NSMinX(line);
    if (tree) {
        left -= v->tree_.head_x;   // 最初の札を入力中の文字の頭に
        if (size.width > area.size.width) {   // 画面より広い (長い文): 選んでいる札が真ん中に来るように隠す
            const CGFloat hidden = size.width - area.size.width;
            v->scroll_ = std::round(std::clamp<CGFloat>((v->tree_.focus_l + v->tree_.focus_r - area.size.width) / 2, 0, hidden));
            size.width = area.size.width;
        }
    }
    CGFloat x = std::max(NSMinX(area), std::min(left, NSMaxX(area) - size.width));
    CGFloat y = NSMinY(line) - 4 - size.height;
    if (y < NSMinY(area)) y = std::min(NSMaxY(line) + 4, NSMaxY(area) - size.height);

    panel_.level = level;
    panel_.hasShadow = !tree;
    [panel_ setFrame:NSMakeRect(std::round(x), std::round(y), size.width, size.height) display:NO];
    v.needsDisplay = YES;
    [panel_ invalidateShadow];
    [panel_ orderFrontRegardless];
}

void CandPanel::hide(const void* owner) {
    if (owner_ != owner) return;
    owner_ = nullptr;
    [panel_ orderOut:nil];
}

}  // namespace mac
}  // namespace shunti
