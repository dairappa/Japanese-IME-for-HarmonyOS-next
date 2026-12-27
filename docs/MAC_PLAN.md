# Mac 版 対応計画

状態: フェーズ 1 の途中（2026-12-23）。IME 本体を書き、CI の試験は合格。実際のアプリでの確認がまだ。

Linux 版と同じ構成で作る。変換と入力の決まりは `desktop/core` と `entry/src/main/cpp/engine.cpp` をそのまま使い、macOS の InputMethodKit（IMKit）とのつなぎと画面を `desktop/mac/` に新しく書く。

## 確かめたこと

計画を作ったときに Linux 上の clang（x86-64）で試した結果。Mac での結果はフェーズ 0 に書く。

| 項目 | 結果 |
|---|---|
| 共通部分と `core_test` のビルド（`-O2 -std=c++17`） | 成功 |
| `core_test`（標準モデル） | 314 件すべて合格 |
| 同（標準モデル、`KKC_NO_SIMD=1`） | 314 件すべて合格 |
| 同（軽量モデル） | 311 件合格・3 件不一致 |
| 8 かなの変換時間 | AVX2 あり 4.6 ms、なし 15.7 ms |

- `KKC_NO_SIMD=1` は AVX2 を使わない汎用の経路。Apple Silicon もこの経路を通るが、コンパイラの作る命令が違うので、速さは別に測った（フェーズ 0 の結果）。
- 軽量モデルの不一致は `space literal` の 3 件（「今日は」が「教派」になる）。試験は標準モデルを前提にしているため、Mac 固有の問題ではないとみている。
- Windows 専用の分岐（`_WIN32`）には、それ以外の OS 向けのコードがすでにある。`ai_learn.h` には `__APPLE__` の分岐もある。
- libc++（macOS の標準ライブラリ）でも、ビルドと試験が通る。

## 設計

| 部分 | 方針 | 理由 |
|---|---|---|
| IME 本体 | Objective-C++（`IMKInputController` の派生） | C++ の `Composer` と `View` を直接扱える |
| 設定画面 | Objective-C++（AppKit）の別アプリ。`ShuntiIME.app` の中に入れ、入力メニューから開く | C++ の `Settings`・`UserDict` をそのまま使える。SwiftUI は両対応のビルドを CMake の 1 回で済ませられないのでやめた |
| プロセス | 1 つ。変換エンジン・学習・ユーザー辞書を共有し、入力欄ごとに `Composer` を持つ | IMKit の IME は 1 プロセスで全アプリを受け持つ。Windows 版の `shunti_host` に当たるものは要らない |
| 候補の窓 | `NSPanel` で自作 | `IMKCandidates` ではツリー表示ができない。macOS 26 で表示が崩れるという第三者の報告もある（[IMKSwift](https://gitee.com/vChewing/IMKSwift)） |
| 切り替え | 「英数」「かな」キーと入力メニュー | macOS の標準の操作に合わせる |
| キー割り当て | 既定を `kotoeri` 型にする。`Ctrl+Space` は外す | `kotoeri` 型は `core/settings.h` にある。`Ctrl+Space` は macOS の入力切り替えとぶつかる |
| 左の文脈 | 入力欄から読む。読めなければ確定した文の履歴を使う | 履歴で代用する仕組みは `Composer` にある |

保存先:

- 設定・学習・ユーザー辞書: `~/Library/Application Support/shunti IME/`
- 辞書の索引: `~/Library/Caches/shunti IME/`
- 辞書とモデル: アプリの `Contents/Resources/`（標準の一式で約 101 MB）

対象は macOS 13 以降、Apple Silicon と Intel の両対応（universal）を想定する。

## 進め方

### フェーズ 0: 土台

- `desktop/mac/CMakeLists.txt` を作り、共通部分と `core_test` を両方の CPU 向けにビルドする。最適化の指定は Android 版（`-O3 -ffp-contract=fast -fno-math-errno`）にそろえる。
- GitHub Actions の macOS で、ビルドと `core_test` を流す。
- 完了の条件: 両方の CPU 向けにビルドでき、`core_test` が標準モデルで全件合格する。Apple Silicon の変換時間を記録する。

結果（universal のビルド、標準モデル。Intel は GitHub Actions の macOS 15、Apple Silicon は手元の Mac）:

| 環境 | `core_test` | 8 かなの変換 | 16 かなの変換 |
|---|---|---|---|
| Intel（Core i7-8700B、AVX2 あり） | 合格 | 7.0 ms | 12.3 ms |
| Intel（同、`KKC_NO_SIMD=1`） | 合格 | 21.5 ms | 36.4 ms |
| Apple Silicon | 合格 | 2.8 ms | 5.5 ms |

- Apple Silicon は専用の計算（NEON 版）なしで、AVX2 を使う Intel より速い。NEON 版は今は要らない。
- GitHub Actions の Mac は、空き不足でジョブが始まらないことがある。どれか 1 つでも動けば、両対応のビルドと試験は確かめられる。
- `core_test` の「typo correction lost when typing longer」は、遅い機械では落ちることがある。変換の速さに合わせて一度に変換する字数（`Composer::calibrate`）が減り、直しの候補が出なくなるため。

### フェーズ 1: 最小の IME

- キー入力、下線つきの入力中の表示、確定、番号つきの候補の窓。
- かな配列に要る「キーを離した」通知が届くかを小さく試す。
- 完了の条件: テキストエディット・Safari・Chrome・VS Code・ターミナルで日本語が打てる。

進み具合:

- [x] ビルド・署名・入力ソースの登録（CI、macOS 26）
- [x] 偽の入力欄での変換・確定・英数とかなの切り替え・候補のクリック（CI）
- [x] 手元の Mac で入力ソースに足して使える（初めて入れたときはログインし直しが要った）
- [ ] テキストエディット
- [ ] Safari
- [ ] Chrome
- [ ] VS Code
- [ ] ターミナル
- [ ] 「キーを離した」通知が届くか（`~/Library/Application Support/shunti IME/key_trace.on` を置くと、`key_trace.txt` に押した・離したの別だけを書く）

前倒しで入れたもの（CI の自動試験は合格。実際のアプリでは未確認）:

- フェーズ 2: 左の文脈、候補のマウス選択、ダークモード、パスワード欄の扱い、ライブ変換の遅延
- フェーズ 3: 設定画面、ユーザー辞書、学習の消去、モデルの切り替え、`.pkg` の作成（`desktop/mac/package.sh`。署名と公証は証明書が要るので未確認）
- フェーズ 4: 候補のツリー表示（設定でオフにできる）、再変換（Control+Shift+R）、確定の取り消し（Control+Delete）、ローマ字の追加（`romaji.tsv`）

### フェーズ 2: 普段使い

- 左の文脈、文節の操作、候補のマウス選択、ライブ変換、ダークモード、複数画面。
- パスワード欄では打った文を残さない（`secure_field`）。
- アプリの切り替えと入力欄の移動で、入力中の文字を失わない。
- 完了の条件: 開発者が常用できる。

### フェーズ 3: 設定と配布

- 設定画面、ユーザー辞書、学習の消去、モデルの切り替え。
- `.pkg` の作成、署名、公証。ライセンス表記は Windows 版の `LICENSE.txt` をもとにする。
- 更新の通知（`core/release_info`、タグは `mac-v`）。
- 完了の条件: 新しい Mac に入れて使え、外す手順も確かめてある。試用版を公開する。

### フェーズ 4: Windows 版に近づける

- 候補のツリー表示、読みの帯、再変換、確定の取り消し、言い換えと校正の表示。
- キー配列（AZIK・かな配列・親指シフトなど）。

### 最初の版に入れないもの

音声入力、クリップボード履歴、手書き。Windows 専用の実装が多いため、フェーズ 4 の後に改めて考える。

## 主なリスク

| リスク | 対応 |
|---|---|
| カーソルの位置や左の文を正しく返さないアプリがある | フェーズ 1 で主なアプリを試す。位置が取れないときは、最後に取れた位置に出す |
| キーを離した通知が安定して届かず、同時押しの配列が動かない | フェーズ 1 で試す。だめなら、フェーズ 4 は同時押しを使わない配列に絞る |
| 入れた後に再ログインが要る（[開発者フォーラムの報告](https://origin-devforums.apple.com/forums/tags/inputmethodkit)） | 導入の手順に書く |

## 未決のこと

| 項目 | 案 | 期限 |
|---|---|---|
| 配布方法 | App Store の外で、公証済みの `.pkg` を配る。[App Store では配れないようだという開発者の投稿](https://developer.apple.com/forums/thread/134115)がある（Apple の公式の見解ではない）。有料の Apple Developer Program への登録が要る | フェーズ 3 の前 |
| 本家（`shuntilettuce` 版）との関係 | 取り込んでもらうなら、先に Issue で相談する。更新の確認先と配布元もこれで決まる | フェーズ 1 の前 |
| 対応する macOS の下限 | macOS 13（ビルドの指定は済み。macOS 13 での動作は未確認） | フェーズ 3 の前 |

フェーズ 1 以降の動作確認には Mac 実機が要る。
