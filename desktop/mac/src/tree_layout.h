// 候補の木 (ツリー表示) の配置。描き方の決まりは Windows 版の cand_window.cpp (layout_tree) と同じ。
// 字の幅の計り方だけを外からもらい、Cocoa を使わない (どの OS でも試験できる)。長さはポイント、原点は左上。
#pragma once
#include <functional>
#include <utility>
#include <vector>

#include "../../core/converter.h"

namespace shunti {
namespace mac {

struct TreeRect {
    float x = 0, y = 0, w = 0, h = 0;
    float right() const { return x + w; }
    float bottom() const { return y + h; }
    float mid_x() const { return x + w / 2; }
    float mid_y() const { return y + h / 2; }
    bool has(float px, float py) const { return px >= x && px < right() && py >= y && py < bottom(); }
    bool hits(const TreeRect& o) const { return x < o.right() && o.x < right() && y < o.bottom() && o.y < bottom(); }
};

struct TreeInput {
    std::vector<TreeNode> nodes;
    int rs = -1, re = -1;          // 選んでいる文節の読みの区間
    std::vector<u16> cands, notes; // その文節の候補と種類
    std::vector<float> scores;     // 候補の強さ (-1 = 分からない)
    int sel = -1;
    int short_n = 0;               // 選ぶ位置がこれ未満のあいだ、先頭のこれだけを出す (0 = 全部)
    int fork = -1;                 // 別の区切りの候補の番号
    int page_size = 9;
    u16 more = u"↓ ほかの候補";
};

enum class TreeFont { Big, Small, Tiny };

struct TreeCard {
    enum Kind { Chip, Pill, Fork };   // 本線の札・下に並ぶ小さな札・選んでいない所の別の区切り
    Kind kind = Chip;
    TreeRect r;
    u16 text, tag;                    // tag = 字の後ろに小さく添える強さ (分からなければ種類)
    float s = -1;                     // 強さ (-1 = 分からない)
    bool sel = false, dashed = false;
    int cand = -1;                    // 押したときに選ぶ候補 (-1 = 選べない)
};
struct TreeLine { float x1, y1, x2, y2, s; };
struct TreeWire { std::vector<std::pair<float, float>> pts; float s; bool on; };   // on = 選んでいる候補の線
struct TreeHint { float cx, y; u16 text; };

struct TreeLayout {
    std::vector<TreeCard> cards;
    std::vector<TreeLine> lines;
    std::vector<TreeWire> wires;      // 灰色の線が先、選んでいる線が最後
    std::vector<TreeHint> hints;
    std::vector<TreeLine> seps;       // 木の候補と残りの候補の間
    std::pair<float, float> dot;      // 本線の始まり
    float w = 0, h = 0;
    float head_x = 0;                 // 最初の札の左 (入力中の文字の頭にそろえる)
    float focus_l = 0, focus_r = 0;   // 選んでいる札と候補の左右 (画面に入りきらないとき、ここを見せる)
    int hit(float x, float y) const;  // その場所の候補の番号 (無ければ -1)
};

// size(字, 字の種類) = 幅と高さ
TreeLayout layout_tree(const TreeInput& in, const std::function<std::pair<float, float>(const u16&, TreeFont)>& size);

struct TreeColor { int r, g, b; };
TreeColor strength_color(float s);                          // 弱い 赤 → オレンジ → 黄 → 黄緑 → 青 強い
TreeColor mix(TreeColor a, TreeColor b, float t);
TreeColor card_color(const TreeCard& c, TreeColor back);    // 札の地の色。back = 明るい・暗い画面の地の色
TreeColor ink_on(TreeColor back);                           // その地の上の字の色

}  // namespace mac
}  // namespace shunti
