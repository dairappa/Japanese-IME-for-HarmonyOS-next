// Mac のキー (仮想キーコードと字) → Composer のキー。Cocoa を使わないので、どの OS でも試験できる。
#pragma once
#include <cstdint>

#include "../../core/composer.h"

namespace shunti {
namespace mac {

struct RawKey {
    uint16_t code = 0;    // 仮想キーコード (物理キーの位置)
    char16_t ch = 0;      // 打たれた字 (配列と Shift を反映したもの。無ければ 0)
    char16_t plain = 0;   // Control・Option を除いた字
    bool shift = false, ctrl = false, option = false, command = false;
};

enum class Action {
    Pass,            // アプリに渡す
    Compose,         // ev を Composer に渡す
    Swallow,         // 何もしない (入力中に、アプリへ渡すと入力中の文字が壊れるキー)
    CommitAndPass,   // 入力中のものを確定してからアプリに渡す (Command つき)
    ToJapanese,      // かな
    ToRoman,         // 英数
    Undo,            // 確定の取り消し (Control+Delete)。できなければアプリに渡す
    Reconvert,       // 選んだ文字の再変換 (Control+Shift+R)。できなければアプリに渡す
};

// composing = 入力中か。キー割り当ては macOS の日本語入力 (ことえり) の型
Action classify(const RawKey& k, bool composing, KeyEvent& ev);

}  // namespace mac
}  // namespace shunti
