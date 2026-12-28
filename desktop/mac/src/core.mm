#import <Foundation/Foundation.h>

#include "core.h"

#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cstdlib>
#include <sstream>

#include "../../core/datetime.h"
#include "cand_panel.h"
#include "defaults.h"

namespace fs = std::filesystem;

namespace shunti {
namespace mac {

fs::path data_dir() {
    if (const char* e = getenv("SHUNTI_DATA_DIR"); e && *e) return e;
    return NSBundle.mainBundle.resourcePath.fileSystemRepresentation;
}

fs::path layouts_dir() {
    if (const char* e = getenv("SHUNTI_LAYOUTS_DIR"); e && *e) return e;
    return data_dir() / "layouts";
}

namespace {
// ファイルを読み取り専用でメモリに写す
const void* map_file(const fs::path& p, size_t& size) {
    const int fd = open(p.c_str(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return nullptr;
    struct stat st {};
    const void* view = nullptr;
    if (fstat(fd, &st) == 0 && st.st_size > 0) {
        void* m = mmap(nullptr, size_t(st.st_size), PROT_READ, MAP_SHARED, fd, 0);
        if (m != MAP_FAILED) {
            view = m;
            size = size_t(st.st_size);
        }
    }
    close(fd);
    return view;
}
}  // namespace

Core::Core()
    : learning(user_dir() / "learned.json"), dict(user_dir() / "userdict.json"), style(user_dir() / "style.json"),
      settings(user_dir() / "settings.json") {
    flow.load(user_dir() / "flow.tsv");
    dir_ = data_dir();
    lex_ = map_file(dir_ / "kkc_lex.bin", lex_size_);
    std::string t;   // 言い換えと校正の表 (無ければ使わない)
    if (read_file(dir_ / "kkc_synonyms.tsv", t)) synonyms.load(t);
    if (read_file(dir_ / "kkc_proof.tsv", t)) proof.load(t);
    refresh_settings();
    if (!conv.ok()) NSLog(@"shunti: 辞書かモデルを開けません (%s)", dir_.c_str());
}

void Core::use_model(const std::string& name) {
    if (!lex_) return;
    std::string file = model_file_name(name);
    std::error_code ec;
    if (!fs::exists(dir_ / file, ec)) file = model_file_name("standard");
    if (file == model_file_) return;
    size_t ms = 0;
    const void* model = map_file(dir_ / file, ms);
    if (!model) return;
    conv.set_latin_mid2(true);   // Mac 版に入れるモデル (標準 S9・軽量 XS6) はどちらも網 mid2 で学んでいる
    if (!conv.open(lex_, lex_size_, model, ms, 2)) {
        munmap(const_cast<void*>(model), ms);
        return;
    }
    if (model_) munmap(const_cast<void*>(model_), model_size_);   // エンジンは開き直したので、前のモデルはもう使っていない
    model_ = model;
    model_size_ = ms;
    model_file_ = file;
    keep = 0;   // モデルが変われば速さも変わる
    std::string t;
    if (read_file(dir_ / "kkc_variants.tsv", t)) conv.set_variants(t);
    if (read_file(dir_ / "kkc_register.bin", t)) conv.set_register(t);
}

void Core::refresh_romaji() {
    const fs::path p = user_dir() / "romaji.tsv";
    std::error_code ec;
    fs::file_time_type stamp = fs::last_write_time(p, ec);
    if (ec) stamp = {};
    if (stamp == romaji_stamp_) return;
    std::string t;
    if (!ec && !read_file(p, t)) return;   // 保存の途中で読めない: 次の打鍵でもう一度
    romaji_stamp_ = stamp;
    romaji_version_++;
    romaji_.clear();
    std::istringstream in(t);
    for (std::string line; std::getline(in, line);) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        const size_t tab = line.find('\t');
        if (line.empty() || line[0] == '#' || tab == std::string::npos) continue;
        romaji_.emplace_back(from_utf8(line.substr(0, tab)), from_utf8(line.substr(tab + 1)));
    }
}

void Core::refresh_settings() {
    refresh_romaji();
    if (!settings.refresh() && applied_) return;
    applied_ = true;
    const Settings& s = settings.get();
    cand_tree_ = cand_tree_on(user_dir(), s);
    g_date_style.full_paren = s.date_full_paren;   // 日付の候補の形
    g_date_style.top = s.date_top;
    use_model(s.model);
    conv.set_suggest(true);
    conv.set_latin(s.latin_auto);
    conv.set_typo(s.typo_fix, typo_bias_of(s.typo_level));
    conv.set_ai_learn(s.ai_learn ? user_dir() / "ai_learn.bin" : fs::path());
    Composer::PAGE = s.page_size;
    CandPanel::shared().set_theme(s.theme);
}

void Core::apply(Composer& c) const {
    const Settings& s = settings.get();
    ComposerOptions& o = c.options;
    o.live = s.live;
    o.live_commit = s.live_commit;
    o.live_display = s.live_display;
    o.live_wait = s.live_wait;
    o.cand_tree = cand_tree_;
    o.learn_unknown_words = s.learn_unknown_words;
    o.infer_readings = s.infer_readings && s.learn_unknown_words;
    o.rephrase = s.rephrase;
    o.proofread = s.proofread;
    o.space_literal = s.space_literal;
    o.punct_commit = s.punct_commit;
    o.learn_log = s.learn_log;
    o.caps_alpha = s.caps_alpha;
    o.space_fullwidth = s.space_fullwidth;
    o.punct = s.punct;
    o.digits_fullwidth = s.digits_fullwidth;
    o.half_symbols = from_utf8(s.half_symbols);
    o.numpad = s.numpad;
    o.private_mode = s.private_mode;
    o.ctx_max = size_t(std::clamp(s.ctx_left, 0, CTX_LIMIT));
    o.rctx_max = size_t(std::clamp(s.ctx_right, 0, CTX_LIMIT));
    if (keep && !c.calibrated()) c.set_keep(keep);
}

Core& core() {
    static Core* c = new Core();
    return *c;
}

}  // namespace mac
}  // namespace shunti
