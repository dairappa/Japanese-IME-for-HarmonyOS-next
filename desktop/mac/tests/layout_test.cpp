// キー配列とのつなぎ (src/layout_input.cpp) の試験。Cocoa を使わないので、どの OS でも動く。
//   layout_test <desktop/layouts> <作業用のフォルダ>
#include <cstdio>
#include <set>

#include "../../core/store.h"
#include "../src/layout_input.h"

using namespace shunti;
using namespace shunti::mac;
namespace fs = std::filesystem;

static int failures = 0;
static void check(const char* name, bool ok, const std::string& got = "") {
    printf("%s %s%s%s\n", ok ? "ok  " : "FAIL", name, got.empty() ? "" : ": ", got.c_str());
    if (!ok) failures++;
}

enum : uint16_t { A = 0x00, F = 0x03, J = 0x26, K = 0x28, W = 0x0D, U = 0x20, SPACE = 0x31, EISU = 0x66, KANA = 0x68 };

static fs::path g_user, g_bundled;

struct Driver {
    LayoutInput in;
    std::set<uint16_t> held;
    uint64_t t = 1000;
    std::string got;   // 出た字と {打鍵}
    explicit Driver(const char* name, int thumbs = 0) {
        Settings s;
        s.layout = name;
        s.layout_thumbs = thumbs;
        in.configure(s, g_user, g_bundled);
    }
    void put(const LayoutInput::Outs& o) {
        for (auto& x : o) got += x.text.empty() ? "{" + x.key + "}" : to_utf8(x.text);
    }
    bool down(uint16_t c, bool shift = false, bool repeat = false) {
        LayoutInput::Outs o;
        held.insert(c);
        const bool r = in.down(c, shift, repeat, t, o);
        put(o);
        return r;
    }
    // notify = 離した通知が IME に届く
    bool up(uint16_t c, bool notify) {
        held.erase(c);
        if (!notify) return false;
        LayoutInput::Outs o;
        const bool r = in.up(c, t, o);
        put(o);
        return r;
    }
    void wait(int ms) {
        for (int i = 0; i < ms; i += 8) {
            t += 8;
            if (in.busy()) put(in.poll(t, [this](uint16_t c) { return held.count(c) > 0; }));
        }
    }
    std::string take() { return std::exchange(got, {}); }
};

int main(int argc, char** argv) {
    if (argc < 3) return 2;
    g_bundled = argv[1];
    g_user = argv[2];
    std::error_code ec;
    fs::remove_all(g_user, ec);
    fs::create_directories(g_user, ec);

    check("33 layouts", list_layouts(g_user, g_bundled).size() == 33);
    write_file_atomic(g_user / "layout_mine.tsv", "#! name 自分の配列\n#! kind letters\na\tz\n");
    bool mine = false;
    for (auto& l : list_layouts(g_user, g_bundled)) mine |= l.id == "mine" && l.name == "自分の配列";
    check("user layout listed", mine);

    {
        Driver d("");
        check("no layout passes", !d.down(A) && !d.in.busy());
        Driver o("onishi");
        check("letters", o.down(W) && o.take() == "l");
        o.wait(16);
        check("letters shift", o.down(W, true) && o.take() == "L");
        Driver m("mine");
        check("user layout", m.down(A) && m.take() == "z" && !m.down(W));
        Driver a("azik");
        check("romaji keeps keys", !a.down(A) && a.in.layout().romaji_pairs().size() > 100);
        Driver c("act");
        check("romaji with key map", c.down(W) && !c.take().empty());
        Driver bad("../layouts/onishi");
        check("path in name is refused", !bad.down(W));
    }
    for (bool notify : {true, false}) {   // 離した通知が届くとき・届かないとき
        printf("---- key up %s\n", notify ? "delivered" : "not delivered");
        Driver d("naginata");
        auto tap = [&](std::initializer_list<uint16_t> ks) {   // 少しずつずらして押し、押した順に離す
            for (uint16_t k : ks) { d.down(k); d.wait(16); }
            d.wait(48);
            for (uint16_t k : ks) { d.up(k, notify); d.wait(8); }
            d.wait(24);
            return d.take();
        };
        auto same = [](const char* name, const std::string& got, const char* want) { check(name, got == want, got); };
        same("single", tap({J}), "あ");
        same("chord", tap({J, F}), "が");
        same("space shift", tap({SPACE, K}), "も");
        same("space alone", tap({SPACE}), "{space}");
        same("editing key", tap({U}), "{bs}");
        check("released", !d.in.busy());
        d.down(K);   // 押したまま: 時間切れで単打
        d.wait(150);
        same("long press", d.take(), "い");
        d.down(K, false, true);
        same("repeat", d.take(), "い");
        d.up(K, notify);
        d.wait(300);
        check("long press released", !d.in.busy());
        d.down(J);   // 決まる前に配列の外のキー (Enter など)
        d.put(d.in.flush(d.t));
        same("flush", d.take(), "あ");
        check("flush leaves nothing", !d.in.busy());

        Driver n("nicola");
        n.down(EISU);
        n.wait(24);
        n.down(A);
        n.wait(48);
        n.up(A, notify);
        n.wait(8);
        n.up(EISU, notify);
        n.wait(40);
        const std::string shifted = n.take();
        n.down(A);
        n.wait(48);
        n.up(A, notify);
        n.wait(40);
        const std::string plain = n.take();
        check("nicola thumb", !shifted.empty() && !plain.empty() && shifted != plain && shifted[0] != '{', plain + " / " + shifted);
        n.down(KANA);
        n.wait(48);
        n.up(KANA, notify);
        n.wait(40);
        same("nicola thumb alone", n.take(), "{henkan}");
        Driver s("nicola", 1);
        s.down(SPACE);
        s.wait(48);
        s.up(SPACE, notify);
        s.wait(40);
        same("space as thumb alone", s.take(), "{space}");
    }
    printf(failures ? "%d FAILED\n" : "all ok\n", failures);
    return failures ? 1 : 0;
}
