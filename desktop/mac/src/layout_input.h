// キー配列 (desktop/layouts/*.tsv。AZIK・大西配列・JIS かな・NICOLA・薙刀式など) と Mac のキーのつなぎ。
// 配列の判定は共通部分 (core/layout.h)。Cocoa を使わないので、どの OS でも試験できる。
//
// 同時押しの判定には「キーを離した」ことが要る。IMKit がその通知を必ず届けるとは限らないので、
// 押している間は短い間隔で poll を呼び、キーが今も押されているかを尋ねて、離したことを自分で見つける。
#pragma once
#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include "../../core/layout.h"
#include "../../core/settings.h"

namespace shunti {
namespace mac {

// 仮想キーコード → 配列の表のキーの名前 (物理キーの位置)。英数 = lthumb、かな = rthumb。無ければ空
std::string layout_key_name(uint16_t code);

struct LayoutInfo { std::string id, name, author; Layout::Kind kind; };
// 選べる配列。user = 自分で足した配列 (layout_<名前>.tsv) を置くフォルダ、bundled = 配った表のフォルダ
std::vector<LayoutInfo> list_layouts(const std::filesystem::path& user, const std::filesystem::path& bundled);

class LayoutInput {
public:
    using Outs = std::vector<Layout::Out>;
    // 設定に合わせる。配列が替わったら true (ローマ字の表を作り直す)
    bool configure(const Settings& s, const std::filesystem::path& user, const std::filesystem::path& bundled);
    const Layout& layout() const { return layout_; }
    // 押した・離した (t はミリ秒)。配列が受け持つキーなら true。決まった分を out に足す
    bool down(uint16_t code, bool shift, bool repeat, uint64_t t, Outs& out);
    bool up(uint16_t code, uint64_t t, Outs& out);
    Outs poll(uint64_t t, const std::function<bool(uint16_t)>& held);   // 時間切れと、離したキーを調べる
    Outs flush(uint64_t t);   // 待っているものを今の時点で決める (配列の外のキーを押した・入力欄を離れた)
    bool busy() const { return !down_.empty() || layout_.waiting(); }   // poll を呼び続ける間
    void reset();

private:
    struct Held { uint16_t code; uint64_t gone; };   // gone = 離れているのを初めて見た時刻 (0 = 押している)
    uint64_t clock(uint64_t t) { return last_ = t > last_ ? t : last_; }   // 通知と poll の時刻が前後しても戻さない
    Layout layout_;
    std::string name_;
    std::map<std::string, Held> down_;
    uint64_t last_ = 0;
    bool up_seen_ = false;   // 離した通知が届いたことがある (届くなら、そちらを先に待つ)
};

}  // namespace mac
}  // namespace shunti
