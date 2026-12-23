// 設定・学習・ユーザー辞書のフォルダ (IME と設定アプリで同じ所を見る)。
#pragma once
#import <Foundation/Foundation.h>

#include <cstdlib>
#include <filesystem>

namespace shunti {
namespace mac {

// ~/Library/Application Support/shunti IME ($SHUNTI_USER_DIR があればそこ)
inline std::filesystem::path user_dir() {
    std::filesystem::path d;
    if (const char* e = getenv("SHUNTI_USER_DIR"); e && *e) {
        d = e;
    } else {
        NSString* base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
        d = std::filesystem::path(base.fileSystemRepresentation) / "shunti IME";
    }
    std::error_code ec;
    std::filesystem::create_directories(d, ec);
    return d;
}

}  // namespace mac
}  // namespace shunti
