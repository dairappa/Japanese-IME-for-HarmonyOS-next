// 共通部分と違う、Mac 版だけの既定 (IME と設定アプリで同じものを使う)。
#pragma once
#include <filesystem>

#include "../../core/settings.h"

namespace shunti {
namespace mac {

// ツリー表示: 共通の既定はオフ。Mac 版は、設定をまだ一度も保存していなければオンにする
inline bool cand_tree_on(const std::filesystem::path& dir, const Settings& s) {
    std::error_code ec;
    return std::filesystem::exists(dir / "settings.json", ec) ? s.cand_tree : true;
}

}  // namespace mac
}  // namespace shunti
