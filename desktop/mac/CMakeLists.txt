# Mac 版。変換は Windows・Linux 版と同じ共通部分 (desktop/core) と変換エンジン (entry/src/main/cpp/engine.cpp)。
# 今は共通部分と試験だけ (IME 本体はこれから。docs/MAC_PLAN.md)。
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
  ${CORE}/text.cpp ${CORE}/romaji.cpp ${CORE}/store.cpp ${CORE}/settings.cpp ${CORE}/converter.cpp ${CORE}/style.cpp ${CORE}/release_info.cpp ${CORE}/composer.cpp ${CORE}/flow.cpp ${CORE}/layout.cpp ${CORE}/typo_alts.cpp ${CORE}/datetime.cpp ${CORE}/rephrase.cpp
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
