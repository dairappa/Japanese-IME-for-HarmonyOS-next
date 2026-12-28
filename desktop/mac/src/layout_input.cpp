#include "layout_input.h"

#include <algorithm>

#include "../../core/store.h"

namespace fs = std::filesystem;

namespace shunti {
namespace mac {

std::string layout_key_name(uint16_t code) {
    // Carbon の HIToolbox/Events.h の kVK_ANSI_* と kVK_JIS_* の値
    static const std::map<uint16_t, const char*> NAMES = {
        {0x12, "1"}, {0x13, "2"}, {0x14, "3"}, {0x15, "4"}, {0x17, "5"}, {0x16, "6"}, {0x1A, "7"}, {0x1C, "8"}, {0x19, "9"}, {0x1D, "0"},
        {0x1B, "-"}, {0x18, "="},
        {0x0C, "q"}, {0x0D, "w"}, {0x0E, "e"}, {0x0F, "r"}, {0x11, "t"}, {0x10, "y"}, {0x20, "u"}, {0x22, "i"}, {0x1F, "o"}, {0x23, "p"},
        {0x21, "["}, {0x1E, "]"},
        {0x00, "a"}, {0x01, "s"}, {0x02, "d"}, {0x03, "f"}, {0x05, "g"}, {0x04, "h"}, {0x26, "j"}, {0x28, "k"}, {0x25, "l"}, {0x29, ";"},
        {0x27, "'"}, {0x32, "`"}, {0x2A, "\\"},
        {0x06, "z"}, {0x07, "x"}, {0x08, "c"}, {0x09, "v"}, {0x0B, "b"}, {0x2D, "n"}, {0x2E, "m"}, {0x2B, ","}, {0x2F, "."}, {0x2C, "/"},
        {0x31, "space"}, {0x5E, "ro"}, {0x5D, "yen"}, {0x66, "lthumb"}, {0x68, "rthumb"},
    };
    const auto it = NAMES.find(code);
    return it == NAMES.end() ? std::string() : it->second;
}

std::vector<LayoutInfo> list_layouts(const fs::path& user, const fs::path& bundled) {
    std::map<std::string, LayoutInfo> found;
    auto scan = [&](const fs::path& dir, const std::string& prefix) {
        std::error_code ec;
        for (fs::directory_iterator it(dir, ec), end; !ec && it != end; it.increment(ec)) {
            std::string id = it->path().stem().string();
            if (it->path().extension() != ".tsv" || id.compare(0, prefix.size(), prefix) != 0) continue;
            id.erase(0, prefix.size());
            std::string t;
            Layout l;
            if (id.empty() || !read_file(it->path(), t) || !l.load(t)) continue;
            found[id] = {id, l.name().empty() ? id : l.name(), l.author(), l.kind()};
        }
    };
    scan(bundled, "");
    scan(user, "layout_");   // 同じ名前なら自分で足したほう
    std::vector<LayoutInfo> out;
    for (auto& [id, i] : found) out.push_back(i);
    std::sort(out.begin(), out.end(), [](const LayoutInfo& a, const LayoutInfo& b) { return a.name < b.name; });
    return out;
}

bool LayoutInput::configure(const Settings& s, const fs::path& user, const fs::path& bundled) {
    const std::string name = s.layout == "none" ? std::string() : s.layout;
    const bool changed = name != name_;
    if (changed) {
        name_ = name;
        layout_ = Layout();
        down_.clear();
        // 名前はファイル名の一部になるので、フォルダの区切りを含むものは読まない
        if (!name.empty() && name.find('/') == std::string::npos)
            for (const fs::path& p : {user / ("layout_" + name + ".tsv"), bundled / (name + ".tsv")}) {
                std::string t;
                if (read_file(p, t) && layout_.load(t)) break;
            }
    }
    layout_.window_ms = uint64_t(std::max(0, s.layout_window));
    layout_.overlap_ratio = s.layout_overlap / 100.0;
    layout_.thumbs = s.layout_thumbs;
    layout_.continuous = s.layout_continuous;
    layout_.thumb_tap = s.layout_thumb_tap;
    layout_.repeat = s.layout_repeat;
    return changed;
}

static void add(LayoutInput::Outs& out, const LayoutInput::Outs& more) { out.insert(out.end(), more.begin(), more.end()); }

bool LayoutInput::down(uint16_t code, bool shift, bool repeat, uint64_t t, Outs& out) {
    if (!layout_.loaded()) return false;
    const std::string k = layout_.map_key(layout_key_name(code));
    if (k.empty() || !layout_.handles(k)) return false;
    t = clock(t);
    const bool held = down_.count(k) > 0;
    if (repeat && !layout_.repeat) return true;
    if (held && !repeat) add(out, layout_.up(k, t));   // 離したのを見落としていた
    down_[k] = {code, 0};
    add(out, layout_.down(k, shift, t));
    return true;
}

bool LayoutInput::up(uint16_t code, uint64_t t, Outs& out) {
    const std::string k = layout_.map_key(layout_key_name(code));
    up_seen_ = true;
    if (k.empty() || !down_.erase(k)) return false;
    add(out, layout_.up(k, clock(t)));
    return true;
}

LayoutInput::Outs LayoutInput::poll(uint64_t t, const std::function<bool(uint16_t)>& held) {
    Outs out;
    t = clock(t);
    for (auto it = down_.begin(); it != down_.end();) {
        Held& h = it->second;
        if (held(h.code)) h.gone = 0;
        else if (!h.gone) h.gone = std::max<uint64_t>(t, 1);
        if (h.gone && t - h.gone >= (up_seen_ ? 200 : 0)) {
            add(out, layout_.up(it->first, t));
            it = down_.erase(it);
        } else {
            ++it;
        }
    }
    add(out, layout_.tick(t));
    return out;
}

LayoutInput::Outs LayoutInput::flush(uint64_t t) {
    Outs out;
    if (!layout_.waiting()) return out;
    t = clock(t);
    for (auto& [k, h] : down_) add(out, layout_.up(k, t));   // 全部離したことにすると、今の重なりで組か単打に決まる
    down_.clear();
    add(out, layout_.tick(t));
    return out;
}

void LayoutInput::reset() {
    layout_.reset();
    down_.clear();
}

}  // namespace mac
}  // namespace shunti
