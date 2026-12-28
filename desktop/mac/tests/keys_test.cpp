// Mac のキー割り当て (src/keys.cpp) の試験。Cocoa を使わないので、どの OS でも動く。
#include <cstdio>

#include "../src/keys.h"

using namespace shunti;
using namespace shunti::mac;

static int failures = 0;
static void check(const char* name, bool ok) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    if (!ok) failures++;
}

static RawKey raw(uint16_t code, char16_t ch, char16_t plain = 0) {
    RawKey k;
    k.code = code;
    k.ch = ch;
    k.plain = plain ? plain : ch;
    return k;
}

int main() {
    KeyEvent ev;
    RawKey k = raw(0x00, u'a');
    check("a", classify(k, false, ev) == Action::Compose && ev.key == Key::Char && ev.ch == u'a' && !ev.raw);
    k.command = true;
    check("command idle", classify(k, false, ev) == Action::Pass);
    check("command composing", classify(k, true, ev) == Action::CommitAndPass);
    k = raw(0x00, 1, u'a');
    k.ctrl = true;
    check("ctrl+a idle", classify(k, false, ev) == Action::Pass);
    check("ctrl+a composing", classify(k, true, ev) == Action::Compose && ev.key == Key::Home && !ev.ctrl);
    k = raw(0x28, 0x0B, u'k');
    k.ctrl = true;
    check("ctrl+k", classify(k, true, ev) == Action::Compose && ev.key == Key::F7);
    k = raw(0x22, 0x09, u'i');
    k.ctrl = true;
    check("ctrl+i", classify(k, true, ev) == Action::Compose && ev.key == Key::Left && ev.shift && !ev.ctrl);
    k = raw(0x26, 0x0A, u'J');
    k.ctrl = k.shift = true;
    check("ctrl+shift+j", classify(k, false, ev) == Action::ToJapanese);
    k = raw(0x29, 0, u':');
    k.ctrl = k.shift = true;
    check("ctrl+shift+;", classify(k, false, ev) == Action::ToRoman);
    k = raw(0x0F, 0x12, u'R');
    k.ctrl = k.shift = true;
    check("ctrl+shift+r", classify(k, false, ev) == Action::Reconvert && classify(k, true, ev) != Action::Reconvert);
    k = raw(0x33, 0x7F);
    k.ctrl = true;
    check("ctrl+delete", classify(k, false, ev) == Action::Undo && classify(k, true, ev) != Action::Undo);
    check("kana", classify(raw(0x68, 0), true, ev) == Action::ToJapanese);
    check("eisu", classify(raw(0x66, 0), true, ev) == Action::ToRoman);
    k = raw(0x00, 0xE5, u'a');
    k.option = true;
    check("option idle", classify(k, false, ev) == Action::Pass);
    check("option composing", classify(k, true, ev) == Action::Swallow);
    check("yen", classify(raw(0x5D, 0xA5), false, ev) == Action::Compose && ev.ch == u'\\');
    check("keypad 7", classify(raw(0x59, u'7'), false, ev) == Action::Compose && ev.ch == u'7' && ev.raw);
    check("keypad 8", classify(raw(0x5B, u'8'), false, ev) == Action::Compose && ev.ch == u'8' && ev.raw);
    check("return", classify(raw(0x24, u'\r'), false, ev) == Action::Compose && ev.key == Key::Enter);
    check("backspace", classify(raw(0x33, 0x7F), true, ev) == Action::Compose && ev.key == Key::Backspace);
    check("F5 idle", classify(raw(0x60, 0xF708), false, ev) == Action::Pass);
    k = raw(0x7B, 0xF702);
    k.shift = true;
    check("shift+left", classify(k, true, ev) == Action::Compose && ev.key == Key::Left && ev.shift);
    printf(failures ? "%d FAILED\n" : "all ok\n", failures);
    return failures ? 1 : 0;
}
