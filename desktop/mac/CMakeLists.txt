# Mac 版。変換は Windows・Linux 版と同じ共通部分 (desktop/core) と変換エンジン (entry/src/main/cpp/engine.cpp)。
# IME 本体は InputMethodKit のアプリ ShuntiIME.app。入れるのは desktop/mac/install.sh (docs/MAC_PLAN.md)。
#   python3 tools/fetch_ai_assets.py
#   cmake -S desktop/mac -B desktop/build/mac && cmake --build desktop/build/mac -j && ctest --test-dir desktop/build/mac --output-on-failure
cmake_minimum_required(VERSION 3.20)
# どちらも project() より前に決める (コマンドで渡した値が優先)
set(CMAKE_OSX_DEPLOYMENT_TARGET "13.0" CACHE STRING "動く macOS の下限")
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "Apple Silicon と Intel の両対応")
project(shunti-mac VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Threads REQUIRED)

get_filename_component(ROOT ${CMAKE_CURRENT_SOURCE_DIR}/../.. ABSOLUTE)
set(CORE ${ROOT}/desktop/core)
set(ENGINE ${ROOT}/entry/src/main/cpp)
set(RAWFILE ${ROOT}/entry/src/main/resources/rawfile)

add_library(shunti_core STATIC
  ${CORE}/text.cpp ${CORE}/romaji.cpp ${CORE}/store.cpp ${CORE}/settings.cpp ${CORE}/converter.cpp ${CORE}/style.cpp ${CORE}/release_info.cpp ${CORE}/composer.cpp ${CORE}/flow.cpp ${CORE}/layout.cpp ${CORE}/typo_alts.cpp ${CORE}/datetime.cpp ${CORE}/rephrase.cpp ${CORE}/unknown_words.cpp
  ${ENGINE}/engine.cpp ${ENGINE}/glide.cpp ${ENGINE}/glide_nn.cpp)
target_include_directories(shunti_core PUBLIC ${ENGINE})
target_link_libraries(shunti_core PUBLIC Threads::Threads)
# 最適化の指定は Android・HarmonyOS 版と同じ (Release の -O3 に足す)
target_compile_options(shunti_core PRIVATE -ffp-contract=fast -fno-math-errno)

enable_testing()
add_executable(core_test ${ROOT}/desktop/tests/core_test.cpp)
target_link_libraries(core_test PRIVATE shunti_core)
# 辞書とモデルは試験を流すときに要る (ビルドには要らない)。作業用のフォルダは試験ごとに分ける
add_test(NAME core COMMAND core_test ${RAWFILE}/kkc_lex.bin ${RAWFILE}/kkc_model.bin ${CMAKE_CURRENT_BINARY_DIR}/work)
# Intel で AVX2 を使わない経路 (Apple Silicon では上と同じ計算)
add_test(NAME core_no_simd COMMAND core_test ${RAWFILE}/kkc_lex.bin ${RAWFILE}/kkc_model.bin ${CMAKE_CURRENT_BINARY_DIR}/work_no_simd)
set_tests_properties(core_no_simd PROPERTIES ENVIRONMENT "KKC_NO_SIMD=1")

# 本線で足された共通部分の試験 (文節ごとの候補・追加の辞書)
add_executable(segment_cands_test ${ROOT}/desktop/tests/segment_cands_test.cpp)
target_link_libraries(segment_cands_test PRIVATE shunti_core)
add_test(NAME segment_cands COMMAND segment_cands_test ${RAWFILE}/kkc_lex.bin ${RAWFILE}/kkc_model.bin ${CMAKE_CURRENT_BINARY_DIR}/work_segment)
add_executable(userdict_extra_test ${ROOT}/desktop/tests/userdict_extra_test.cpp)
target_link_libraries(userdict_extra_test PRIVATE shunti_core)
add_test(NAME userdict_extra COMMAND userdict_extra_test ${CMAKE_CURRENT_BINARY_DIR}/work_userdict)

# キー割り当て (Cocoa を使わないので、どの OS でも試せる)
add_executable(keys_test tests/keys_test.cpp src/keys.cpp)
target_link_libraries(keys_test PRIVATE shunti_core)
add_test(NAME keys COMMAND keys_test)

# キー配列 (これも Cocoa を使わない)
add_executable(layout_test tests/layout_test.cpp src/layout_input.cpp)
target_link_libraries(layout_test PRIVATE shunti_core)
add_test(NAME layout COMMAND layout_test ${ROOT}/desktop/layouts ${CMAKE_CURRENT_BINARY_DIR}/work_layout)

# 候補の木の配置 (これも Cocoa を使わない)
add_executable(tree_test tests/tree_test.cpp src/tree_layout.cpp)
target_link_libraries(tree_test PRIVATE shunti_core)
add_test(NAME tree COMMAND tree_test ${RAWFILE}/kkc_lex.bin ${RAWFILE}/kkc_model.bin)

if(NOT APPLE)
  return()   # ここから先は macOS だけ
endif()

# ---------------------------------------------------------------- IME 本体 (ShuntiIME.app)
enable_language(OBJCXX)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)
set(BUNDLE_ID com.shunti.inputmethod.ShuntiIME)   # macOS の決まりで inputmethod を含める

add_library(shunti_mac STATIC src/keys.cpp src/layout_input.cpp src/tree_layout.cpp src/core.mm src/cand_panel.mm src/session.mm)
target_compile_options(shunti_mac PUBLIC $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc> -Wall)
target_link_libraries(shunti_mac PUBLIC shunti_core "-framework Cocoa" "-framework InputMethodKit" "-framework Carbon")

set(RES icons/shunti.icns icons/mode_ja.pdf icons/mode_en.pdf)
add_executable(ShuntiIME MACOSX_BUNDLE src/main.mm src/controller.mm ${RES}
  resources/ja.lproj/InfoPlist.strings resources/en.lproj/InfoPlist.strings)
target_link_libraries(ShuntiIME PRIVATE shunti_mac)
set_source_files_properties(${RES} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
set_source_files_properties(resources/ja.lproj/InfoPlist.strings PROPERTIES MACOSX_PACKAGE_LOCATION Resources/ja.lproj)
set_source_files_properties(resources/en.lproj/InfoPlist.strings PROPERTIES MACOSX_PACKAGE_LOCATION Resources/en.lproj)
set_target_properties(ShuntiIME PROPERTIES MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in)

# 設定アプリ (ShuntiIME.app の中に入れる。入力メニューから開く)
add_library(shunti_settings STATIC src/settings_window.mm src/layout_input.cpp)
target_compile_options(shunti_settings PUBLIC $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc> -Wall)
target_link_libraries(shunti_settings PUBLIC shunti_core "-framework Cocoa" "-framework UniformTypeIdentifiers")
add_executable(ShuntiSettings MACOSX_BUNDLE src/settings_main.mm icons/shunti.icns)
target_link_libraries(ShuntiSettings PRIVATE shunti_settings)
set_target_properties(ShuntiSettings PROPERTIES MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_SOURCE_DIR}/SettingsInfo.plist.in)
add_dependencies(ShuntiIME ShuntiSettings)

# 辞書・モデル・表・ライセンスを入れて、最後に署名する (配る版の署名と公証は別に行う。これは手元で動かすための仮の署名)
set(DATA)
foreach(f ${RAWFILE}/kkc_lex.bin ${RAWFILE}/kkc_model.bin ${RAWFILE}/kkc_variants.tsv ${RAWFILE}/kkc_register.bin
          ${RAWFILE}/kkc_synonyms.tsv ${RAWFILE}/kkc_proof.tsv ${ROOT}/models/kkc_model_light.bin)
  if(EXISTS ${f})
    list(APPEND DATA ${f})
  else()
    message(WARNING "${f} がありません (python3 tools/fetch_ai_assets.py で取得してから、もう一度 cmake してください)")
  endif()
endforeach()
file(READ ${ROOT}/desktop/windows/LICENSE.txt LICENSE_TEXT)
string(REPLACE "(Windows 版)" "(Mac 版)" LICENSE_TEXT "${LICENSE_TEXT}")
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/LICENSE.txt "${LICENSE_TEXT}")
add_custom_command(TARGET ShuntiIME POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${DATA} ${CMAKE_CURRENT_BINARY_DIR}/LICENSE.txt $<TARGET_BUNDLE_CONTENT_DIR:ShuntiIME>/Resources
  COMMAND ${CMAKE_COMMAND} -E copy_directory ${ROOT}/desktop/layouts $<TARGET_BUNDLE_CONTENT_DIR:ShuntiIME>/Resources/layouts
  COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_BUNDLE_CONTENT_DIR:ShuntiIME>/Applications
  COMMAND ditto $<TARGET_BUNDLE_DIR:ShuntiSettings> $<TARGET_BUNDLE_CONTENT_DIR:ShuntiIME>/Applications/ShuntiSettings.app
  COMMAND codesign --force --sign - $<TARGET_BUNDLE_CONTENT_DIR:ShuntiIME>/Applications/ShuntiSettings.app
  COMMAND codesign --force --sign - $<TARGET_BUNDLE_DIR:ShuntiIME>
  VERBATIM)

# 偽の入力欄にキーを送る試験
add_executable(session_test tests/session_test.mm)
target_link_libraries(session_test PRIVATE shunti_mac)
file(MAKE_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/shots)
add_test(NAME session COMMAND session_test ${CMAKE_CURRENT_BINARY_DIR}/shots)
set_tests_properties(session PROPERTIES ENVIRONMENT "SHUNTI_DATA_DIR=${RAWFILE};SHUNTI_LAYOUTS_DIR=${ROOT}/desktop/layouts;SHUNTI_USER_DIR=${CMAKE_CURRENT_BINARY_DIR}/work_session")

# 設定の窓を動かす試験
add_executable(settings_test tests/settings_test.mm)
target_link_libraries(settings_test PRIVATE shunti_settings)
add_test(NAME settings COMMAND settings_test ${CMAKE_CURRENT_BINARY_DIR}/shots)
set_tests_properties(settings PROPERTIES ENVIRONMENT "SHUNTI_LAYOUTS_DIR=${ROOT}/desktop/layouts;SHUNTI_USER_DIR=${CMAKE_CURRENT_BINARY_DIR}/work_settings")
