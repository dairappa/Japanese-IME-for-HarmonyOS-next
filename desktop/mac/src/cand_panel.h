// 候補の窓。IMKCandidates は使わず自分で描く (種類の添え字・提案の行・候補の木のため)。
// 候補の一覧 (枠のある窓) か候補の木 (背景が無く、札と線だけが浮いて見える) のどちらかを出す。
#pragma once
#import <Cocoa/Cocoa.h>

#include <functional>
#include <string>
#include <vector>

#include "../../core/text.h"
#include "tree_layout.h"

namespace shunti {
namespace mac {

struct PanelContent {
    std::vector<u16> cands, notes;   // 候補と、右に薄く添える種類
    int sel = -1;                    // 選んでいる候補 (-1 = まだ選んでいない)
    int page_size = 9;
    std::vector<u16> head;           // 上に 1 行ずつ出すもの (提案・文の流れの続き)
    int head_sel = -1;
    NSString* head_label = nil;      // その見出し
    u16 strip;                       // 一番上に出す、打ったままの読み (ライブ変換のとき)
    u16 notice;                      // 新語追加の確認の本文 (あれば、これとボタンだけを出す)
    TreeInput tree;                  // 候補の木 (nodes が空なら一覧で出す)
};

class CandPanel {
public:
    static CandPanel& shared();   // 窓は 1 つを使い回す
    // line = 入力中の字の画面上の四角 (原点は左下)。owner = 出した人 (hide で、ほかの人の窓を消さないため)
    void show(const void* owner, const PanelContent& c, NSRect line, NSInteger level, std::function<void(int)> on_cand,
              std::function<void(int)> on_head, std::function<void(int)> on_notice = nullptr);   // on_notice: 0 = 追加、1 = キャンセル
    void hide(const void* owner);
    bool visible() const;
    void set_theme(const std::string& theme);   // auto (macOS に合わせる)・light・dark
    NSView* view() const;   // 試験で絵にするため

private:
    CandPanel();
    NSPanel* panel_;
    const void* owner_ = nullptr;
};

}  // namespace mac
}  // namespace shunti
