#include "tree_layout.h"

#include <algorithm>
#include <cmath>
#include <string>

namespace shunti {
namespace mac {

namespace {
constexpr float kChipH = 22, kGap = 12, kPad = 8, kForkH = 20, kStep = 24, kBend = 4;
constexpr float kSure = 0.9f, kFaint = 0.03f;   // これ以上なら別の候補を出さない・これ未満の別の候補は出さない
constexpr int kMaxAlts = 4, kMore = 5;
constexpr TreeColor kBlue = {47, 111, 237};     // shunti IME の青

u16 ascii(const std::string& s) { return u16(s.begin(), s.end()); }
u16 percent(float s) { return ascii(std::to_string(int(std::lround(s * 100)))); }
}  // namespace

int TreeLayout::hit(float x, float y) const {
    for (const TreeCard& c : cards)
        if (c.cand >= 0 && c.r.has(x, y)) return c.cand;
    return -1;
}

TreeLayout layout_tree(const TreeInput& in, const std::function<std::pair<float, float>(const u16&, TreeFont)>& size) {
    TreeLayout out;
    const float mid = kPad + kChipH / 2;          // 本線の高さ
    const float under = kPad + kChipH + 6;        // 下に並ぶ札の始まり
    const auto focused = [&](const TreeWord& w) { return w.rs < in.re && w.re > in.rs; };

    // 小さな札。cx = 中央、top = 字の上
    const auto pill = [&](const u16& text, float s, const u16& note, float cx, float top) {
        TreeCard c;
        c.kind = TreeCard::Pill;
        c.text = text;
        c.s = s;
        c.tag = s >= 0 ? percent(s) : note;
        const auto z = size(text, TreeFont::Small);
        const float w = z.first + 10 + (c.tag.empty() ? 0 : size(c.tag, TreeFont::Tiny).first + 4);
        c.r = {cx - w / 2, top - 1, w, z.second + 2};
        return c;
    };
    // 本線から札へ、基板の配線のように直角に降りる線 (角は 45 度)。x = 降りる所
    const auto wire = [&](const TreeRect& r, float x, float s, bool on) {
        const float y = r.mid_y();
        return TreeWire{{{x, mid}, {x, y - kBend}, {x + kBend, y}, {r.x, y}}, s, on};
    };

    struct Alt { TreeCard card; TreeWire wire; };
    std::vector<Alt> alts;            // 選んでいない札の別の候補
    std::vector<TreeCard> forks;      // 選んでいない所の別の区切り (高さは最後に決める)
    float col_x = -1, col_w = 0, fork_right = -1, bottom = kPad + kChipH + 4;

    float x = kPad + 6, px = kPad;
    out.dot = {px, mid};
    for (const TreeNode& n : in.nodes) {
        if (n.main.empty()) continue;
        const float node_x = x;
        float right = x;
        bool focus_here = false;
        for (const TreeWord& w : n.main) {
            const bool sel = focused(w), head = sel && !in.cands.empty() && col_x < 0;   // head = 候補の列が下に続く札 (候補の 1 つ目)
            focus_here |= sel;
            TreeCard c;
            c.text = head ? in.cands[0] : w.surface;
            c.s = head && !in.scores.empty() && in.scores[0] >= 0 ? in.scores[0] : w.s;
            if (c.s >= 0) c.tag = percent(c.s);
            c.sel = head ? in.sel <= 0 : sel && in.cands.empty();
            c.cand = head ? 0 : -1;
            const float tag_w = c.tag.empty() ? 0 : size(c.tag, TreeFont::Tiny).first + 4;
            const float cw = std::max(26.f, size(c.text, TreeFont::Big).first + tag_w + 14);
            // 確信していない語だけ別の候補を下に。札より幅が広ければ、隣とぶつからないように札の間を空ける
            std::vector<TreeCard> under_cards;
            float side = 0;
            if (!head && w.s >= 0 && w.s < kSure)
                for (const auto& a : w.alts) {
                    if (a.second < kFaint || int(under_cards.size()) >= kMaxAlts) continue;
                    under_cards.push_back(pill(a.first, a.second, {}, 0, under + kStep * float(under_cards.size())));
                    side = std::max(side, (under_cards.back().r.w - cw) / 2);
                }
            x += side;
            c.r = {x, kPad, cw, kChipH};
            out.lines.push_back({px, mid, x, mid, w.link});
            for (TreeCard& a : under_cards) {
                a.r.x += c.r.mid_x();
                bottom = std::max(bottom, a.r.bottom() + 4);
                const float wx = std::min(c.r.x - 6, a.r.x - 6);
                alts.push_back({a, wire(a.r, wx, a.s, false)});
            }
            if (head) { col_x = x; col_w = cw; }
            out.cards.push_back(std::move(c));
            px = x + cw;
            right = px + side;
            x = right + kGap;
        }
        if (n.fork.empty()) continue;
        if (focus_here) { fork_right = px; continue; }
        // 区間の幅を読みの長さで分けたセル (字が入らなければ区間を広げる)
        const float gap = 2;
        std::vector<float> need;
        float sum = gap * float(n.fork.size() - 1);
        int len = 0;
        for (const TreeWord& w : n.fork) {
            need.push_back(size(w.surface, TreeFont::Small).first + 12);
            sum += need.back();
            len += w.re - w.rs;
        }
        const float width = std::max(right - node_x, sum);
        float cx = node_x;
        for (size_t j = 0; j < n.fork.size(); j++) {
            const TreeWord& w = n.fork[j];
            TreeCard c;
            c.kind = TreeCard::Fork;
            c.text = w.surface;
            c.s = w.s;
            c.r = {cx, 0, need[j] + (len > 0 ? (width - sum) * float(w.re - w.rs) / float(len) : 0), kForkH};
            cx = c.r.right() + gap;
            forks.push_back(std::move(c));
        }
        x = std::max(right, node_x + width) + kGap;
    }
    out.head_x = out.cards.empty() ? kPad : out.cards.front().r.x;
    for (const TreeCard& c : out.cards)
        if (c.sel || c.cand >= 0) {
            out.focus_l = out.focus_r == 0 ? c.r.x : std::min(out.focus_l, c.r.x);
            out.focus_r = std::max(out.focus_r, c.r.right());
        }

    // 選んでいる文節の候補の列: 最初は木の候補 (と別の区切り) だけ。その下で ↓ を押すと残りを 5 個ずつ
    std::vector<TreeWire> wires;
    if (col_x >= 0) {
        const int n = int(in.cands.size()), page = std::max(1, in.page_size), sel = std::min(in.sel, n - 1);
        const bool brief = in.short_n > 0 && in.short_n < n;
        std::vector<int> rows;   // -1 = 区切りの線
        const auto add = [&](int from, int count) { for (int i = from; i < std::min(n, from + count); i++) rows.push_back(i); };
        if (brief) {
            add(0, in.short_n);
            if (sel >= in.short_n) {
                rows.push_back(-1);
                add(in.short_n + (sel - in.short_n) / kMore * kMore, kMore);
            }
        } else {
            add(std::max(sel, 0) / page * page, page);
        }
        const float cx = col_x + col_w / 2;
        float y = under;
        for (int i : rows) {
            if (i == 0) continue;   // 1 つ目は上の札
            if (i < 0) {
                out.seps.push_back({col_x + 4, y - 1, col_x + col_w - 4, y - 1, 0});
                y += 4;
                continue;
            }
            const size_t k = size_t(i);
            TreeCard c = pill(in.cands[k], k < in.scores.size() ? in.scores[k] : -1.f, k < in.notes.size() ? in.notes[k] : u16(), cx, y);
            c.r.x = std::max(c.r.x, col_x);   // 札より幅が広ければ、線が降りる所を空けて左をそろえる
            c.sel = i == sel;
            c.dashed = i == in.fork;
            c.cand = i;
            if (c.dashed && fork_right > c.r.right()) {
                // 別の区切りの文は、区切りが変わる範囲の幅まで伸ばす。隣の別の候補を 2 つ以上潰すなら伸ばさない
                const TreeRect wide = {col_x, c.r.y, fork_right - col_x, c.r.h};
                if (std::count_if(alts.begin(), alts.end(), [&](const Alt& a) { return a.card.r.hits(wide); }) <= 1) c.r = wide;
            }
            // 重なる隣の別の候補は出さない
            alts.erase(std::remove_if(alts.begin(), alts.end(), [&](const Alt& a) { return a.card.r.hits(c.r); }), alts.end());
            wires.push_back(wire(c.r, col_x - 6, std::max(c.s, 0.f), c.sel));
            out.focus_l = std::min(out.focus_l, c.r.x);
            out.focus_r = std::max(out.focus_r, c.r.right());
            bottom = std::max(bottom, c.r.bottom() + 4);
            y += kStep;
            out.cards.push_back(std::move(c));
        }
        u16 hint;
        if (brief && sel < in.short_n) hint = in.more;
        else if (!brief && n > page) hint = ascii(std::to_string(std::max(sel, 0) + 1) + " / " + std::to_string(n));
        if (!hint.empty()) {
            out.hints.push_back({cx, y - 2, hint});
            bottom = std::max(bottom, y - 2 + size(hint, TreeFont::Tiny).second + 2);
        }
    }
    for (Alt& a : alts) {
        out.cards.push_back(std::move(a.card));
        wires.push_back(std::move(a.wire));
    }
    std::stable_sort(wires.begin(), wires.end(), [](const TreeWire& a, const TreeWire& b) { return a.on < b.on; });
    out.wires = std::move(wires);
    if (!forks.empty()) {   // 選んでいない所の別の区切りは、いちばん下に
        for (TreeCard& c : forks) {
            c.r.y = bottom + 4;
            out.cards.push_back(std::move(c));
        }
        bottom += 4 + kForkH + 4;
    }

    // 幅の広い候補や案内が左にはみ出したら、全体を右にずらす
    float l = 0, r = 0;
    for (const TreeCard& c : out.cards) { l = std::min(l, c.r.x - kPad); r = std::max(r, c.r.right()); }
    for (const TreeWire& w : out.wires) l = std::min(l, w.pts.front().first - kPad);
    for (const TreeHint& h : out.hints) {
        const float half = size(h.text, TreeFont::Tiny).first / 2;
        l = std::min(l, h.cx - half - 4);
        r = std::max(r, h.cx + half);
    }
    if (l < 0) {
        for (auto& c : out.cards) c.r.x -= l;
        for (auto* v : {&out.lines, &out.seps}) for (auto& t : *v) { t.x1 -= l; t.x2 -= l; }
        for (auto& t : out.wires) for (auto& p : t.pts) p.first -= l;
        for (auto& t : out.hints) t.cx -= l;
        out.dot.first -= l;
        out.head_x -= l;
        out.focus_l -= l;
        out.focus_r -= l;
        r -= l;
    }
    out.w = std::ceil(r + kPad);
    out.h = std::ceil(bottom + kPad / 2);
    return out;
}

TreeColor mix(TreeColor a, TreeColor b, float t) {
    const auto f = [t](int x, int y) { return int(float(x) + float(y - x) * t); };
    return {f(a.r, b.r), f(a.g, b.g), f(a.b, b.b)};
}

TreeColor strength_color(float s) {
    static const std::pair<float, TreeColor> kStops[] = {
        {0.f, {0xE5, 0x39, 0x35}}, {0.15f, {0xFF, 0x8A, 0x1F}}, {0.4f, {0xFF, 0xD2, 0x1A}}, {0.7f, {0x8B, 0xD3, 0x2E}}, {1.f, kBlue}};
    s = std::clamp(s, 0.f, 1.f);
    for (int i = 0; i < 4; i++)
        if (s <= kStops[i + 1].first)
            return mix(kStops[i].second, kStops[i + 1].second, (s - kStops[i].first) / (kStops[i + 1].first - kStops[i].first));
    return kBlue;
}

TreeColor card_color(const TreeCard& c, TreeColor back) {
    if (c.kind == TreeCard::Pill) return mix(back, strength_color(std::max(c.s, 0.f)), 0.85f);   // 強さが分からない = ほぼ 0
    if (c.s < 0) return mix(back, kBlue, 0.7f);
    return c.kind == TreeCard::Fork ? mix(back, strength_color(c.s), 0.8f) : strength_color(c.s);
}

TreeColor ink_on(TreeColor c) {
    const float l = (0.299f * float(c.r) + 0.587f * float(c.g) + 0.114f * float(c.b)) / 255.f;
    return l > 0.58f ? TreeColor{0x1D, 0x24, 0x33} : TreeColor{255, 255, 255};
}

}  // namespace mac
}  // namespace shunti
