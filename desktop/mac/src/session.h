// 入力欄 1 つの入力の状態。キーを Composer に渡し、確定した文・入力中の文字・候補の窓を出す。
// Windows 版の text_service・Linux 版の ShuntiState と同じ役目。IMKit のサーバーに依らないので、偽の入力欄で試験できる。
#pragma once
#import <Cocoa/Cocoa.h>
#import <InputMethodKit/InputMethodKit.h>

#include <functional>
#include <memory>

#include "../../core/composer.h"
#include "keys.h"

namespace shunti {
namespace mac {

using Client = id<IMKTextInput, NSObject>;

class Session {
public:
    Session();
    ~Session();
    bool key(NSEvent* event, Client client);   // 扱ったら true (アプリに渡さない)
    void activate();                           // 入力欄に入った
    void finish(Client client);                // 見えているまま確定する (入力欄を離れた・入力の種類を替えた)
    void set_japanese(bool on, Client client);
    bool japanese() const { return japanese_; }
    NSString* composed() const;                // 入力中の文字
    void hide_panel();
    // 「英数」の入力ソースを足していないとき、英数キーで ABC などに切り替える。切り替えたら true (無ければ自分の英数にする)
    std::function<bool()> to_ascii;

private:
    // replace = 入力中の文字で置き換える範囲 (確定の取り消し。ふつうは入力中の文字かカーソルの所)
    void apply(Client client, NSRange replace = NSMakeRange(NSNotFound, NSNotFound));
    bool undo(Client client);
    bool reconvert(Client client);
    void arm_live_wait();
    void update_panel(Client client);
    void click(int index, void (Composer::*select)(int));
    u16 left_context(Client client, NSUInteger at) const;   // at より左の文
    NSRect line_rect(Client client, int index);

    Composer composer_;
    bool japanese_;
    bool marked_ = false;       // 入力欄に入力中の文字を出している
    bool applying_ = false;     // 入力欄を触っている間に、アプリから確定を求められても入れ子にしない
    u16 left_;                  // 打ち始めたときのカーソルの左の文
    Client client_ = nil;   // 候補の窓をクリックしたときに入れる先
    NSRect last_rect_ = NSZeroRect;
    uint32_t romaji_version_ = 0;   // 反映したローマ字の表の版
    std::shared_ptr<int> live_wait_ = std::make_shared<int>(0);   // 打つ手が止まるのを待つ番号 (打つたびに進める)
};

}  // namespace mac
}  // namespace shunti
