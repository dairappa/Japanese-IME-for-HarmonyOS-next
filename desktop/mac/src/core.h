// 変換エンジン・学習・ユーザー辞書 (IMKit の IME は 1 つのプロセスで全部のアプリを受け持つので、プロセスに 1 つ)。
#pragma once
#include <filesystem>
#include <string>

#include "../../core/composer.h"
#include "../../core/converter.h"
#include "../../core/rephrase.h"
#include "../../core/settings.h"
#include "../../core/store.h"
#include "user_dir.h"

namespace shunti {
namespace mac {

std::filesystem::path data_dir();   // アプリの Contents/Resources ($SHUNTI_DATA_DIR があればそこ)
std::filesystem::path layouts_dir();   // 配ったキー配列の表 ($SHUNTI_LAYOUTS_DIR があればそこ)

struct Core {
    Converter conv;
    Learning learning;
    UserDict dict;
    SentenceFlow flow;
    StyleLog style;
    Synonyms synonyms;
    Proofreader proof;
    SettingsFile settings;
    size_t keep = 0;   // 一度に変換する字数 (Composer::calibrate の結果。入力欄ごとに測り直さない)

    Core();
    void refresh_settings();   // settings.json が変わっていれば読み直して、変換エンジンに反映する
    void apply(Composer& c) const;
    // ローマ字の表に足す綴り (設定のフォルダの romaji.tsv。綴り<TAB>かな、# の行は説明)。romaji_version は変わるたびに増える
    const std::vector<std::pair<u16, u16>>& romaji() const { return romaji_; }
    uint32_t romaji_version() const { return romaji_version_; }

private:
    void use_model(const std::string& name);
    std::filesystem::path dir_;
    const void* lex_ = nullptr;
    size_t lex_size_ = 0;
    const void* model_ = nullptr;
    size_t model_size_ = 0;
    std::string model_file_;
    bool applied_ = false;
    bool cand_tree_ = true;
    void refresh_romaji();
    std::vector<std::pair<u16, u16>> romaji_;
    std::filesystem::file_time_type romaji_stamp_{};
    uint32_t romaji_version_ = 0;
};

Core& core();   // 最初に呼んだときに開く (閉じない)

}  // namespace mac
}  // namespace shunti
