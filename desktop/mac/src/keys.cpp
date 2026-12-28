#include "keys.h"

namespace shunti {
namespace mac {

namespace {

// Carbon の HIToolbox/Events.h の kVK_* と同じ値
enum : uint16_t {
    VK_Return = 0x24, VK_Tab = 0x30, VK_Space = 0x31, VK_Delete = 0x33, VK_Escape = 0x35, VK_ForwardDelete = 0x75,
    VK_Home = 0x73, VK_End = 0x77, VK_PageUp = 0x74, VK_PageDown = 0x79,
    VK_Left = 0x7B, VK_Right = 0x7C, VK_Down = 0x7D, VK_Up = 0x7E,
    VK_F6 = 0x61, VK_F7 = 0x62, VK_F8 = 0x64, VK_F9 = 0x65, VK_F10 = 0x6D,
    VK_KeypadDecimal = 0x41, VK_KeypadMultiply = 0x43, VK_KeypadPlus = 0x45, VK_KeypadDivide = 0x4B, VK_KeypadEnter = 0x4C,
    VK_KeypadMinus = 0x4E, VK_KeypadEquals = 0x51, VK_Keypad0 = 0x52, VK_Keypad7 = 0x59, VK_Keypad8 = 0x5B, VK_Keypad9 = 0x5C,
    VK_JIS_KeypadComma = 0x5F, VK_JIS_Eisu = 0x66, VK_JIS_Kana = 0x68,
};

bool named_key(uint16_t code, Key& key) {
    switch (code) {
        case VK_Return: case VK_KeypadEnter: key = Key::Enter; return true;
        case VK_Tab: key = Key::Tab; return true;
        case VK_Space: key = Key::Space; return true;
        case VK_Delete: key = Key::Backspace; return true;
        case VK_ForwardDelete: key = Key::Delete; return true;
        case VK_Escape: key = Key::Escape; return true;
        case VK_Home: key = Key::Home; return true;
        case VK_End: key = Key::End; return true;
        case VK_PageUp: key = Key::PageUp; return true;
        case VK_PageDown: key = Key::PageDown; return true;
        case VK_Left: key = Key::Left; return true;
        case VK_Right: key = Key::Right; return true;
        case VK_Up: key = Key::Up; return true;
        case VK_Down: key = Key::Down; return true;
        case VK_F6: key = Key::F6; return true;
        case VK_F7: key = Key::F7; return true;
        case VK_F8: key = Key::F8; return true;
        case VK_F9: key = Key::F9; return true;
        case VK_F10: key = Key::F10; return true;
        default: return false;
    }
}

char16_t keypad_char(uint16_t code) {
    if (code >= VK_Keypad0 && code <= VK_Keypad7) return char16_t(u'0' + (code - VK_Keypad0));
    switch (code) {
        case VK_Keypad8: return u'8';
        case VK_Keypad9: return u'9';
        case VK_KeypadDecimal: return u'.';
        case VK_KeypadMultiply: return u'*';
        case VK_KeypadPlus: return u'+';
        case VK_KeypadMinus: return u'-';
        case VK_KeypadDivide: return u'/';
        case VK_KeypadEquals: return u'=';
        case VK_JIS_KeypadComma: return u',';
        default: return 0;
    }
}

char16_t lower(char16_t c) { return c >= u'A' && c <= u'Z' ? char16_t(c + 32) : c; }

// 入力中の Control + 字 (ことえりの型)。割り当ての無い字は false
bool control_key(char16_t c, KeyEvent& ev) {
    ev.ctrl = false;
    ev.shift = false;
    switch (c) {
        case u'j': ev.key = Key::F6; return true;                     // ひらがな
        case u'k': ev.key = Key::F7; return true;                     // カタカナ
        case u';': ev.key = Key::F8; return true;                     // 半角カタカナ
        case u'l': ev.key = Key::F9; return true;                     // 全角英字
        case u':': case u'\'': ev.key = Key::F10; return true;        // 半角英字 (JIS は : 、US は同じ位置の ')
        case u'i': ev.key = Key::Left; ev.shift = true; return true;  // 文節を縮める
        case u'o': ev.key = Key::Right; ev.shift = true; return true; // 文節を伸ばす
        case u'b': ev.key = Key::Left; return true;
        case u'f': ev.key = Key::Right; return true;
        case u'p': ev.key = Key::Up; return true;
        case u'n': ev.key = Key::Down; return true;
        case u'a': ev.key = Key::Home; return true;
        case u'e': ev.key = Key::End; return true;
        case u'h': ev.key = Key::Backspace; return true;
        case u'd': ev.key = Key::Delete; return true;
        case u'm': ev.key = Key::Enter; return true;
        default: return false;
    }
}

}  // namespace

Action classify(const RawKey& k, bool composing, KeyEvent& ev) {
    ev = KeyEvent();
    if (k.command) return composing ? Action::CommitAndPass : Action::Pass;
    if (k.code == VK_JIS_Kana) return Action::ToJapanese;
    if (k.code == VK_JIS_Eisu) return Action::ToRoman;
    if (k.ctrl && k.shift && !k.option) {   // かな・英数キーの無いキーボードで (macOS の日本語入力と同じ)
        const char16_t c = lower(k.plain);
        if (c == u'j') return Action::ToJapanese;
        if (c == u';' || c == u':' || c == u'+') return Action::ToRoman;   // US の Shift+; は : 、JIS は +
        if (c == u'r' && !composing) return Action::Reconvert;
    }
    if (k.ctrl && !k.shift && !k.option && !composing && k.code == VK_Delete) return Action::Undo;
    ev.shift = k.shift;
    ev.ctrl = k.ctrl;
    ev.alt = k.option;
    if (named_key(k.code, ev.key)) return Action::Compose;
    if (k.ctrl && !k.option) {
        if (!composing) return Action::Pass;
        return control_key(lower(k.plain), ev) ? Action::Compose : Action::Swallow;
    }
    if (k.ctrl || k.option) return composing ? Action::Swallow : Action::Pass;
    ev.key = Key::Char;
    if (const char16_t c = keypad_char(k.code)) {   // テンキー: 打ったまま
        ev.ch = c;
        ev.raw = true;
        return Action::Compose;
    }
    // 0xF700〜0xF8FF は矢印・ファンクションキーなど (NSEvent の機能キーの字)
    if (k.ch < 0x20 || k.ch == 0x7F || (k.ch >= 0xF700 && k.ch <= 0xF8FF)) return composing ? Action::Swallow : Action::Pass;
    ev.ch = k.ch == 0x00A5 ? u'\\' : k.ch;   // JIS の Mac の ¥ キー。共通部分は \ を ￥ にする
    return Action::Compose;
}

}  // namespace mac
}  // namespace shunti
