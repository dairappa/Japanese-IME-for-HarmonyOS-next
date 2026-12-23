#include "cand_panel.h"

#include <algorithm>
#include <cmath>

using shunti::u16;
using shunti::mac::PanelContent;

static NSString* ns(const u16& s) {
    return [NSString stringWithCharacters:reinterpret_cast<const unichar*>(s.data()) length:s.size()];
}

namespace {
constexpr CGFloat kPad = 5, kRowPad = 3, kNumWidth = 20, kNoteGap = 14, kSide = 8, kMaxWidth = 640;
struct Row { NSRect rect; int index; bool head; };
}  // namespace

@interface ShuntiCandView : NSView {
@public
    PanelContent content_;
    std::function<void(int)> on_cand_, on_head_;
    std::vector<Row> rows_;
    NSRect label_rect_, foot_rect_;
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

- (NSSize)relayout {
    rows_.clear();
    label_rect_ = foot_rect_ = NSZeroRect;
    const CGFloat row_h = std::ceil(main_font().ascender - main_font().descender) + kRowPad * 2 + 2;
    const CGFloat small_h = std::ceil(small_font().ascender - small_font().descender) + 4;
    const int first = [self firstOnPage];
    const int last = std::min(int(content_.cands.size()), first + std::max(1, content_.page_size));
    CGFloat w = 60;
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
    if (!content_.head.empty()) {
        if (content_.head_label) {
            label_rect_ = NSMakeRect(kPad + kSide, y, w - kSide * 2, small_h);
            y += small_h;
        }
        for (size_t i = 0; i < content_.head.size(); i++, y += row_h) rows_.push_back({NSMakeRect(kPad, y, w, row_h), int(i), true});
        if (last > first) y += 5;   // 区切りの線の分
    }
    for (int i = first; i < last; i++, y += row_h) rows_.push_back({NSMakeRect(kPad, y, w, row_h), i, false});
    if ([self footText].length) {
        foot_rect_ = NSMakeRect(kPad + kSide, y + 1, w - kSide * 2, small_h);
        y += small_h + 1;
    }
    return NSMakeSize(w + kPad * 2, y + kPad);
}

- (void)drawRect:(NSRect)dirty {
    NSBezierPath* bg = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:8 yRadius:8];
    [NSColor.windowBackgroundColor setFill];
    [bg fill];
    [NSColor.separatorColor setStroke];
    [bg stroke];
    if (!NSIsEmptyRect(label_rect_)) [content_.head_label drawInRect:label_rect_ withAttributes:attrs(small_font(), NSColor.secondaryLabelColor)];
    const int first = [self firstOnPage];
    bool prev_head = false;
    for (const Row& r : rows_) {
        if (prev_head && !r.head) {
            [NSColor.separatorColor setFill];
            NSRectFillUsingOperation(NSMakeRect(kPad, r.rect.origin.y - 3, r.rect.size.width, 1), NSCompositingOperationSourceOver);
        }
        prev_head = r.head;
        const bool sel = r.index == (r.head ? content_.head_sel : content_.sel);
        if (sel) {
            [NSColor.selectedContentBackgroundColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:r.rect xRadius:5 yRadius:5] fill];
        }
        NSColor* fg = sel ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor;
        NSColor* dim = sel ? NSColor.alternateSelectedControlTextColor : NSColor.secondaryLabelColor;
        NSRect t = NSInsetRect(r.rect, kSide, kRowPad);
        const CGFloat small_y = r.rect.origin.y + (r.rect.size.height - (small_font().ascender - small_font().descender)) / 2;
        if (!r.head) {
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
        [ns(r.head ? content_.head[size_t(r.index)] : content_.cands[size_t(r.index)]) drawInRect:t withAttributes:attrs(main_font(), fg)];
    }
    if (!NSIsEmptyRect(foot_rect_)) [[self footText] drawInRect:foot_rect_ withAttributes:attrs(small_font(), NSColor.secondaryLabelColor)];
}

- (void)mouseUp:(NSEvent*)event {
    const NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    for (const Row& r : rows_) {
        if (!NSPointInRect(p, r.rect)) continue;
        const int index = r.index;   // 呼んだ先で窓の中身が変わるので、写してから呼ぶ
        auto f = r.head ? on_head_ : on_cand_;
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
                     std::function<void(int)> on_head) {
    owner_ = owner;
    ShuntiCandView* v = static_cast<ShuntiCandView*>(panel_.contentView);
    v->content_ = c;
    v->on_cand_ = std::move(on_cand);
    v->on_head_ = std::move(on_head);
    const NSSize size = [v relayout];

    // 入力中の字がある画面 (無ければ主画面) の中に収める。下に入らなければ字の上に出す
    NSScreen* screen = NSScreen.mainScreen;
    const NSPoint at = NSMakePoint(NSMinX(line), NSMidY(line));
    for (NSScreen* s in NSScreen.screens)
        if (NSPointInRect(at, s.frame)) { screen = s; break; }
    const NSRect area = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1280, 800);
    CGFloat x = std::max(NSMinX(area), std::min(NSMinX(line), NSMaxX(area) - size.width));
    CGFloat y = NSMinY(line) - 4 - size.height;
    if (y < NSMinY(area)) y = std::min(NSMaxY(line) + 4, NSMaxY(area) - size.height);

    panel_.level = level;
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
