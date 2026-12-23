// 入力欄 1 つの入力の状態。キーを Composer に渡し、確定した文・入力中の文字・候補の窓を出す。
// Windows 版の text_service・Linux 版の ShuntiState と同じ役目。IMKit のサーバーに依らないので、偽の入力欄で試験できる。
#pragma once
#import <Cocoa/Cocoa.h>
#import <InputMethodKit/InputMethodKit.h>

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

private:
    void apply(Client client);
    void update_panel(Client client);
    void click(int index, void (Composer::*select)(int));
    u16 left_context(Client client) const;
    NSRect line_rect(Client client, int index);

    Composer composer_;
    bool japanese_;
    bool marked_ = false;       // 入力欄に入力中の文字を出している
    bool applying_ = false;     // 入力欄を触っている間に、アプリから確定を求められても入れ子にしない
    u16 left_;                  // 打ち始めたときのカーソルの左の文
    __weak Client client_ = nil;   // 候補の窓をクリックしたときに入れる先
    NSRect last_rect_ = NSZeroRect;
};

}  // namespace mac
}  // namespace shunti
