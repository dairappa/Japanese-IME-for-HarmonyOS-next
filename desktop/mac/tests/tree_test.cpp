// 候補の木の配置の試験。辞書とモデルを開いて実際に変換し、札が重ならないか・候補が全部出ているかを確かめる。
//   tree_test <kkc_lex.bin> <kkc_model.bin> [SVG を書くフォルダ]
#include <cstdio>
#include <fstream>
#include <string>

#include "../../core/composer.h"
#include "../../core/store.h"
#include "../src/tree_layout.h"

using namespace shunti;
using namespace shunti::mac;

static int failures = 0;
static void check(const std::string& name, bool ok) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name.c_str());
    if (!ok) failures++;
}

static std::pair<float, float> size(const u16& t, TreeFont f) {   // 全角 = 字の大きさ、半角 = その 0.6
    const float em = f == TreeFont::Big ? 14 : f == TreeFont::Small ? 12 : 9;
    float w = 0;
    for (char16_t c : t) w += c < 0x80 ? em * 0.6f : em;
    return {w, em * 1.25f};
}

static TreeInput input(const View& v) {
    TreeInput in;
    in.nodes = v.tree;
    in.rs = v.tree_rs;
    in.re = v.tree_re;
    in.cands = v.cands;
    in.notes = v.cand_notes;
    in.scores = v.cand_scores;
    in.sel = v.cand_sel;
    in.short_n = v.cand_short;
    in.fork = v.cand_fork;
    return in;
}

static void svg(const std::string& path, const TreeLayout& t) {
    std::ofstream o(path);
    const TreeColor back = {0xFB, 0xFB, 0xFC};
    auto rgb = [](TreeColor c) { return "rgb(" + std::to_string(c.r) + "," + std::to_string(c.g) + "," + std::to_string(c.b) + ")"; };
    o << "<svg xmlns='http://www.w3.org/2000/svg' width='" << t.w * 2 << "' height='" << t.h * 2 << "' viewBox='0 0 " << t.w << " " << t.h
      << "' font-family='WenQuanYi Zen Hei'><rect width='100%' height='100%' fill='#ddd'/>";
    for (auto& l : t.lines) o << "<line x1='" << l.x1 << "' y1='" << l.y1 << "' x2='" << l.x2 << "' y2='" << l.y2 << "' stroke='" << rgb(strength_color(l.s)) << "' stroke-width='" << 0.8 + 2.4 * l.s << "'/>";
    for (auto& w : t.wires) {
        o << "<polyline fill='none' stroke='" << (w.on ? rgb(strength_color(w.s)) : "#888") << "' points='";
        for (auto& p : w.pts) o << p.first << "," << p.second << " ";
        o << "'/>";
    }
    for (auto& c : t.cards) {
        const TreeColor b = card_color(c, back);
        o << "<rect rx='4' x='" << c.r.x << "' y='" << c.r.y << "' width='" << c.r.w << "' height='" << c.r.h << "' fill='" << rgb(b) << "'"
          << (c.sel ? " stroke='#0b2a6b' stroke-width='1.6'" : c.dashed ? " stroke='#2f6fed' stroke-dasharray='3'" : "") << "/><text text-anchor='middle' x='"
          << c.r.mid_x() << "' y='" << c.r.mid_y() + 4 << "' font-size='" << (c.kind == TreeCard::Chip ? 14 : 12) << "' fill='" << rgb(ink_on(b)) << "'>"
          << to_utf8(c.text) << "<tspan font-size='9'> " << to_utf8(c.tag) << "</tspan></text>";
    }
    for (auto& h : t.hints) o << "<text text-anchor='middle' font-size='9' x='" << h.cx << "' y='" << h.y + 9 << "'>" << to_utf8(h.text) << "</text>";
    o << "</svg>";
}

// どんな変換でも守ること
static bool sane(const TreeInput& in, const TreeLayout& t) {
    bool ok = t.w > 0 && t.h > 0;
    for (size_t i = 0; i < t.cards.size(); i++) {
        const TreeRect& r = t.cards[i].r;
        if (r.x < 0 || r.y < 0 || r.right() > t.w || r.bottom() > t.h) { printf("     はみ出し: %s\n", to_utf8(t.cards[i].text).c_str()); ok = false; }
        for (size_t j = i + 1; j < t.cards.size(); j++)
            if (r.hits(t.cards[j].r)) { printf("     重なり: %s と %s\n", to_utf8(t.cards[i].text).c_str(), to_utf8(t.cards[j].text).c_str()); ok = false; }
    }
    int sel = 0;
    for (auto& c : t.cards) {
        sel += c.sel;
        if (c.cand >= 0 && (c.text != in.cands[size_t(c.cand)] || t.hit(c.r.mid_x(), c.r.mid_y()) != c.cand)) ok = false;
        if (c.sel && !in.cands.empty() && c.cand != std::max(0, in.sel)) ok = false;
    }
    if (sel != 1) { printf("     選んでいる札が %d 個\n", sel); ok = false; }
    int on = 0;
    for (auto& w : t.wires) on += w.on;
    if (on != (in.sel > 0 ? 1 : 0)) { printf("     選んでいる線が %d 本 (sel %d)\n", on, in.sel); ok = false; }
    return ok;
}

int main(int argc, char** argv) {
    if (argc < 3) return 2;
    std::string lex, model;
    Converter conv;
    if (!read_file(argv[1], lex) || !read_file(argv[2], model) || !conv.open(lex.data(), lex.size(), model.data(), model.size(), 1)) { fprintf(stderr, "辞書とモデルを開けません\n"); return 2; }
    const std::string dir = argc > 3 ? argv[3] : "";
    const auto press = [](Composer& c, Key k, char16_t ch = 0) {
        KeyEvent e;
        e.key = k;
        e.ch = ch;
        c.press(e);
    };

    int shots = 0;
    bool saw_fork = false, saw_more = false, saw_hint = false, saw_alt = false;
    for (const char* text : {"kyouhaiitenkidesune", "kikai", "kishanokishagakishadekishasita", "kokodehakimonowonuidekudasai", "ashitahaamegafuru",
                             "kanojohakitainisitagatteugokihajimeta", "kouennikoudousuru", "a",
                             "watasihakinoutomodatitoeiganimiikimasitagatotemoomosirokattadesu"}) {
        Composer c(&conv, nullptr, nullptr);
        c.options.cand_tree = true;
        for (const char* p = text; *p; p++) press(c, Key::Char, char16_t(*p));
        press(c, Key::Space);
        bool ok = true;
        for (int seg = 0; seg < 6; seg++) {
            for (int down = 0; down < 14; down++) {
                const TreeInput in = input(c.view());
                if (in.nodes.empty()) { ok = false; break; }
                const TreeLayout t = layout_tree(in, size);
                if (!sane(in, t)) { printf("     %s 文節 %d 候補 %d\n", text, seg, down); ok = false; }
                for (auto& x : t.cards) {
                    saw_fork |= x.kind == TreeCard::Fork || x.dashed;
                    saw_alt |= x.kind == TreeCard::Pill && x.cand < 0;
                }
                saw_more |= !t.seps.empty();
                saw_hint |= !t.hints.empty();
                if (!dir.empty() && seg < 2 && (down == 0 || down == 1 || down == 6)) svg(dir + "/tree_" + std::to_string(shots++) + ".svg", t);
                press(c, Key::Down);
            }
            press(c, Key::Right);
        }
        check(std::string("tree ") + text, ok);
    }
    check("tree shows other splits", saw_fork);
    check("tree shows other words", saw_alt);
    check("tree shows the rest below a line", saw_more);
    check("tree shows a hint", saw_hint);

    // 強さの分からない候補には種類を添える。選んでいない迷う所は別の区切りを下に
    TreeInput in;
    TreeWord a, b, f;
    a.surface = u"機械"; a.rs = 0; a.re = 3; a.s = 0.6f; a.alts = {{u"機会", 0.3f}, {u"奇怪", 0.01f}};
    b.surface = u"を"; b.rs = 3; b.re = 4; b.s = 0.95f; b.alts = {{u"ヲ", 0.05f}};
    f.surface = u"着替えを"; f.rs = 0; f.re = 4; f.s = 0.2f;
    TreeNode n;
    n.main = {a, b};
    n.fork = {f};
    in.nodes = {n};
    in.rs = 9; in.re = 10;
    TreeLayout t = layout_tree(in, size);
    int pills = 0, forks = 0;
    for (auto& c : t.cards) { pills += c.kind == TreeCard::Pill; forks += c.kind == TreeCard::Fork; }
    check("weak and sure words", pills == 1 && forks == 1 && t.cards.size() == 4);
    in.rs = 0; in.re = 3;
    in.cands = {u"機械", u"器械"};
    in.notes = {u"", u"言い換え"};
    in.sel = 1;
    t = layout_tree(in, size);
    check("note without score", t.cards.back().text == u"器械" && t.cards.back().tag == u"言い換え" && sane(in, t));
    check("empty", layout_tree(TreeInput(), size).cards.empty());
    printf(failures ? "%d FAILED\n" : "all ok\n", failures);
    return failures ? 1 : 0;
}
