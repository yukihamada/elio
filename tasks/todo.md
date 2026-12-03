# ElioChat modern model hub — 2026-10-16

## 残件（2026-10-16）
- [ ] TestFlight＋App Store提出／承認後一般公開（本人承認済み）：共有Mac用Actions runnerが0件のため配布停止。信頼済みコード専用runnerの設定承認・準備、Xcode 16.2指定と署名二重経路の修正、候補確定・必須検証後にpush→Actionsで実行する。private判定記録：`.build/release/1.2.43/20261016-preflight.{json,md}`。
- [ ] ローカルモデルの未検証範囲：ダウンロード／読み込み／削除失敗時のエラー表示のUIテスト、MLX確認画面の操作、モデル本体取得・実推論・端末別の実メモリ使用量。今回のUI検証はGGUFダウンロード確認の表示と取消のみで、取得の承諾・通信は行っていない。
- [ ] 配布構成を修正・検証する：ASC最新番号を配布直前に再照合しBuild 59以上へ更新（既報の最新は58、projectは57）。workflowの証明書直接導入とFastfile releaseのmatchを一本化する。正式runnerと署名付きアーカイブは未確認。
- [ ] 実機UI確認：設定→モデル選択、同意の承諾／取消、プロバイダ切替、オフラインエラー、クラウド→ローカルの読み込み、生成停止、日英表示・VoiceOver。
- [ ] 実キーによるモデル一覧取得・推論のライブ検証（現セッションでは行わない）。
- 制約: 実キー通信・課金・コミット・push・公開・大容量依存の取得は行わない。

## 統合仕上げ・実施記録（2026-10-16）
- 配布workflow安全性修正：skip_testsを除去してテスト成功を必須化。versionの三要素数値検証と環境変数受渡しに変更し、run内のGitHub expression直接展開を除去。ASC秘密をargvでなく環境変数から読み、生成ファイルの権限を0600に限定。
- 上記のオフライン回帰：`PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts -p test_release_workflow.py -v` **6 passed**。実workflowから抽出したversion更新と架空キー生成を一時ディレクトリで実行し、不正入力時に原本不変・全version置換・秘密非出力・0600を検証。YAML parse、`ruby -c fastlane/Fastfile`、`git diff --check`成功。actionlintは未導入で未実施。今回Swiftコードは変更せず、Xcodeテスト再実行・署名・uploadは未実施。Xcode 16.2指定・共有Mac runner・署名二重経路の阻害要因は未解消。先のpreflightのpatch digestは変更前の履歴であり、現在候補を表さない。
- ローカルモデル対応後の最新検証：UnitTests **245 passed / 0 failed / 0 skipped**、ModelHubUI **4 passed / 0 failed / 0 skipped**。iPhone 17 Pro / iOS 26.5 Simulator。両結果の`xcrun xcresulttool get test-results summary`を再読取確認。
  - 単体証拠：`/var/folders/5h/3zhkzzk12_1g06p6w2vxc45r0000gn/T/sente/elio-simulator-20261016-1238/Logs/Test/Test-ElioChat-2026.10.16_23-38-51-+0900.xcresult`
  - UI証拠：同ディレクトリの`Test-ElioChat-2026.10.16_23-39-26-+0900.xcresult`。
  - コマンドは下記と同一（UnitTests / ModelHubUI）。追加単体2件はtier別GGUF候補・重量フィルタ・候補集合を検証。追加日英UI2件は設定の推奨表示→ダウンロード確認→取消→再表示→取消を検証。実ダウンロード・実推論成功を意味しない。
- 端末別初期候補を共通化：low=Qwen3 0.6B、medium=1.7B、high/ultra=4B（GGUF）。初回選択と設定一覧へ接続し、recommendedカテゴリも重量フィルタを適用。実測互換性の保証ではなく暫定候補。
- 設定に容量・通信・モデル切替の扱いを伝える日英確認画面と操作失敗表示を追加。MLXは「必要時に取得」と表示し読み込み前にも確認する。生成中・読み込み中の操作を抑止。説明文はシステム言語設定も含め日英選択する。
- 最新の静的確認：`git diff --check`、日英stringsとproject.pbxprojの`plutil -lint`成功。ビルドにはBuiltinMemoStore.swift:22、AppState.swift:422のactor isolation、DeveloperThanksView.swift:286の非推奨API、同:356の未使用値の警告が残る。UI実行にはDebuggerVersionStoreの診断ログがあるがテスト結果は全件Passed。
- コミット・push・公開・実キー通信・モデル重み取得は未実施。配布設定と実機確認の残件は継続。
- 前回検証：ModelHubUI 2 passed / 0 failed / 0 skipped、UnitTests 243 passed / 0 failed / 0 skipped。iPhone 17 Pro / iOS 26.5 Simulator。`xcrun xcresulttool get test-results summary`で件数とPassedを再読取確認（以下の旧結果パスは今回存在未確認）。
  - UI証拠：`/var/folders/5h/3zhkzzk12_1g06p6w2vxc45r0000gn/T/sente/elio-simulator-20261016-1238/Logs/Test/Test-ElioChat-2026.10.16_15-46-04-+0900.xcresult`
  - 単体証拠：同ディレクトリの`Test-ElioChat-2026.10.16_15-47-03-+0900.xcresult`。
  - コマンド：`xcodebuild test -project ElioChat.xcodeproj -scheme ElioChat -testPlan <ModelHubUI|UnitTests> -destination 'platform=iOS Simulator,id=89DED197-9261-45C1-94E3-5948A35A25DA' -derivedDataPath /var/folders/5h/3zhkzzk12_1g06p6w2vxc45r0000gn/T/sente/elio-simulator-20261016-1238 -disableAutomaticPackageResolution -skipPackageUpdates -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -quiet`
- UI失敗の訂正：直前の失敗は画面未表示ではなくOpenAIラベルの不一致。CloudProvider.displayNameを実サービス名に修正し、古いモデル名・件数の表示を除去。名称の単体テストを追加。日英UIで画面表示・OpenAI行・閉じる・元ボタンの操作可能状態を検証。実キー通信や同意承諾は未実施。
- 今回の差分確認：`git diff --check`、`ruby -c fastlane/Fastfile`、project.pbxprojと日英stringsの`plutil -lint`は成功。ビルドはBuiltinMemoStore.swift:22のactor isolation警告を出力（Swift 6モードではエラーとなる旨）。警告ゼロではない。
- 配布構成の読み取り調査：appstore.yml:128-136で証明書を直接導入し、Fastfile:221でさらにmatchを実行する二重経路。Fastfile:250-255の手動exportとprojectの自動署名も要整理。Build番号増分処理なし。今回は配布設定の変更・署名付きarchive・外部への送信は未実施。
- BitNetの確認：現行projectのリンク対象にBitNetなし、Bridging Header:11-16のimportもコメントアウト。現行ターゲットの直接依存ではないため、BitNet LFS不足を解消するための大容量取得は実施しない。クリーンCI checkout全体への影響は未確認。
- 後続のシミュレーター単体テストは242 passed / 0 failed（Test-ElioChat-2026.10.16_15-23-19-+0900.xcresult）。先行の依存不足による停止記録とは区別する。
- ModelHubUI.xctestplanと日英のモデル切替UIテストを追加。初回は2 failed / 0 passed（Test-ElioChat-2026.10.16_15-31-42-+0900.xcresult）：ヘッダーのボタンは存在するが、タップ後に切替画面が現れない。
- 実機iPhone 16 Proは開発用ディスクイメージのマウント失敗でテスト未開始。
- CIのtest失敗握り潰しとASCキー検証の秘密辞書出力を除去。Fastfile betaのASC鍵を環境変数優先に変更。差分・Ruby構文・YAML parseを検証済み。コミット・push・公開未実施。
- シミュレーター実行（本人依頼）：iOS 26.5 / iPhone 17 Pro（89DED197-9261-45C1-94E3-5948A35A25DA）をsimctl boot＋bootstatusで起動確認し、Simulator.appを開いた。
- `xcodebuild test -project ElioChat.xcodeproj -scheme ElioChat -destination 'platform=iOS Simulator,id=89DED197-9261-45C1-94E3-5948A35A25DA' -disableAutomaticPackageResolution -skipPackageUpdates`（専用derivedDataPath/resultBundlePath、CODE_SIGNING_ALLOWED=NO）を実行。パッケージ解決で `local binary target 'llama-cpp' ... Frameworks/llama.xcframework ... does not contain a binary artifact` により停止。アプリのインストール・起動とテストケース実行には未到達。依存パッケージはキャッシュからcheckoutされたが、不足するバイナリの取得やダミー置換はしていない。
- SettingsView: API接続セクションを日英化、キー未登録でもオフラインのモデル選択を可能にし、選択IDをStateへ反映。選択とプロバイダ有効化は別操作と明記。
- APIキー入力をSecureFieldに変更。保存／削除の例外を表示、削除は確認ダイアログ経由。保存・閉じる・スワイプでのdismiss時に入力を消去。キーの取得・通信は実施していない。
- CloudAIConsent: chatwebの従来同意と外部プロバイダ別同意を分離。同意画面ではOpenAIを実名表示。外部同意でchatwebModeEnabledを書き換えない。
- ModelSwitcherView: エラー表示内のState参照のshadowingを修正。オフライン時はプロバイダを書き換える前に停止。ローカル読み込み前にlocalモードへ変更（AppState.loadModelが非local時に読み込みをスキップするため）。
- ChatWorkspaceSwitcherTestsをXcodeテストターゲットに登録。UserDefaultsをテストごとの専用suiteへ隔離し、自己比較テストと実キーチェーン依存テストを除去。
- オフライン同意テスト：担当エージェントによる本番helper切り出しハーネスで8件成功。依存値型を切り出した限定検証であり、アプリターゲット全体のXcode test成功を意味しない。
- 最終構文検証：`xcrun swiftc -parse`でSettingsView / ModelSwitcherView / CloudAIConsentView / ChatView / ModelSelectorView / CloudBackend / ChatModeManager / ChatWorkspaceSwitcherTests / ModelCatalogTests / BackendTestsの10ファイル成功。構文のみで型検査・リンク・UI動作は未確認。
- `plutil -lint`：project.pbxprojおよび日英Localizable.strings成功。4機能prefix（connection_settings / cloud_provider_consent / chat_workspace / model_hub）計85キーの日英集合と書式指定子の一致、common.closeの存在を検証成功。
- `git diff --check`成功。README.md:634の標準テストコマンドを確認。先行ビルドの依存不足をFrameworksの実ファイル一覧でも再確認し、無条件のビルド再試行・依存ダウンロードは行っていない。

## 先行実施記録 (Chat UI 担当分・同意仕様とテストは上記で更新)
1. [x] lessons.md / todo.md / 既存コード実読 (ChatView, ModelSwitcherView, ChatMode.swift, ModelLoader, strings)
2. [x] ヘッダーのモデルピルをモダン化 (モードアイコン+名称、全モード対応、アクセシビリティ、chat_workspace.* キー化) + ChatView が chatModeManager を @StateObject で観測するよう修正
3. [x] ModelSwitcherView を全モード+クラウドプロバイダ対応に拡張: モード行 (local/chatweb/P2P)、CloudProvider 行 (設定済み=現在モデルID表示+タップで ModelSelectorView、未設定=設定誘導)、chatweb/genius 切替時は cloudAIConsentGiven が無ければ既存 CloudAIConsentView を表示 (同意後のみ chatwebModeEnabled=true)、setMode 失敗を可視エラー表示、生成中は切替無効
4. [x] 空状態を有用化 (モード対応の説明・CTA・サジェスチョン、既存 ReadyWelcomeView パターン踏襲)
5. [x] コンポーザー整理 (送信ボタンのグラデーション撤去、アクセシビリティラベル追加)
6. [x] Localizable.strings (ja/en) へ chat_workspace.* を追記 (36キー)
7. [x] 検証: plutil OK、swiftc -parse OK、使用キーと定義キーの一致確認済み。ChatWorkspaceSwitcherTests 追加 (プロバイダ/キー写像・永続化キー・同意ゲート・モード一覧)。フル xcodebuild は llama.xcframework 不在 (sparse checkout) のため不可 — 制限として記録

## 先行実施記録 (Model selector / catalog 担当分)
1. [x] lessons.md / 既存コード実読 (ModelSelectorView, ChatMode.swift CloudProvider, SettingsView 呼出し, CloudBackend の selected_model_* 永続化, KeychainManager, RemoteMCPServer の NoRedirect/上限パターン)
2. [x] ModelSelectorView.swift を全面刷新: ハードコード価格・誇大説明を撤廃し、バンドル fallback (IDのみ・「未確認」バッジ) + 明示アクションのライブ取得 + 検索 + カスタムモデルID入力
3. [x] ModelCatalogFetcher (同一ファイル内 helper, pbx 登録回避): https-only / ephemeral / NoRedirect / 15s timeout / 1MB 上限 / 429 自動再試行なし / キーは Keychain 実行時参照のみ・ログ不出力 / list API のみ (推論なし)
4. [x] model_hub.* ローカライズ (ja/en 各21キー) — 他言語は未追記 (fallback で en)
5. [x] ModelCatalogTests.swift 新規 (fixture パース10ケース、ネットワーク不使用) + pbxproj 登録 (plutil OK)
6. [x] 検証: swiftc -parse OK (両ファイル)、パースロジックのスタンドアロン実行 ALL PASS、plutil OK。フル xcodebuild は llama.xcframework 実体不在のため不可 — 制限として記録。残: 実機/シミュレータでの xcodebuild test、ライブ取得の実キー検証 (開発中は実キー不使用のため未実施)
7. [x] レビュー指摘対応 (第2ラウンド): 8MB上限化、Anthropic limit=1000 / Google pageSize=1000 + 単一ページ・truncated開示 (has_more/nextPageToken)、Google generateContent フィルタ、OpenAI 非チャット系ID除外 (embed/audio/image/realtime等)、live空結果で bundled 復活させない (liveEntries: Optional)、選択ID保持・dedup (mergedEntries 純粋関数化)、価格パースで負/非有限/異常値拒否、価格表示を NumberFormatter currency + model_hub.price.input/output テンプレート化 ($ ハードコード撤廃)。テストはミラーでなくプロダクション関数を verbatim 抽出して swift test 実行 (10/10 PASS)。pbxproj 追加変更なし

# Pure Swift + Metal LLM Inference Engine

## 概要
llama.cpp (C/C++) への依存を排除し、純粋な Swift + Metal で Qwen3-0.6B (Q4_K GGUF) の推論エンジンを実装する。
既存の `LlamaInference.swift` と同じインターフェースを持つ `SwiftInference.swift` として実装し、段階的に置換する。

## 調査結果

### 関連ファイル
- `LocalAIAgent/LLM/LlamaInference.swift` — 現行推論エンジン (llama.cpp wrapper, 800行)
- `LocalAIAgent/LLM/MLXInference.swift` — MLX Swift wrapper (200行, 参考インターフェース)
- `LocalAIAgent/LLM/CoreMLInference.swift` — 統合マネージャ (GGUF/MLX/CoreML を切り替え)
- `LocalAIAgent/LLM/Tokenizer.swift` — 既存トークナイザー (簡易BPE, 本番では llama.cpp 側を使用)
- `LocalAIAgent/LLM/StreamingDecoder.swift` — UTF-8 ストリーミングデコーダー (再利用可能)
- `LocalAIAgent/Models/ModelSettings.swift` — 生成パラメータ (temperature, topP, topK 等)
- `LocalAIAgent/Models/Message.swift` — メッセージモデル (role, content)
- `Frameworks/llama.xcframework` — 現行の C/C++ バイナリ依存 (削除対象)

### 対象モデル: Qwen3-0.6B Q4_K
- Layers: 28, Embedding: 1024, Heads: 16, KV Heads: 8 (GQA)
- FFN: 3072 (SwiGLU → intermediate = 3072, gate + up = 3072 each)
- RoPE theta: 1000000, RMSNorm eps: 1e-6
- Vocab: 151936 (BPE), EOS: 151645, BOS: 151643
- Q4_K quantization: 4-bit with per-block scales (block size 32)
- Model size: ~400MB GGUF

### 既存パターン
- `@MainActor final class` + `ObservableObject` パターン
- `isLoaded` / `isGenerating` / `loadingProgress` の Published プロパティ
- `generate()` は `onToken: @escaping @MainActor (String) -> Void` コールバック
- 推論ループは `DispatchQueue` バックグラウンドで実行、UI dispatch は4トークンごとバッチ
- `formatChatPrompt()` で ChatML テンプレート構築

### 技術的注意点
- Metal shader は `.metal` ファイルとして追加し、Xcode ビルドで自動コンパイル
- Q4_K dequantization は Metal compute shader で実装 (CPU fallback も用意)
- GGUF パーサーは仕様が公開済み (https://github.com/ggml-org/ggml/blob/master/docs/gguf.md)
- BPE トークナイザーは GGUF 内の vocab + merges から構築
- iPhone のメモリ制約: 0.6B Q4_K ≈ 400MB → 4GB デバイスでも動作可能

---

## 実装ステップ

### Phase 1: 基盤 — GGUF Parser + Tokenizer (推定: 中)

- [ ] **Step 1.1**: `LocalAIAgent/LLM/SwiftLLM/GGUFParser.swift` — GGUF バイナリパーサー
  - マジックナンバー検証 (`GGUF` = 0x46475547)
  - ヘッダー読み取り (version, tensor_count, metadata_kv_count)
  - メタデータ KV パース (string, uint32, float32, array 等)
  - テンソルインフォ読み取り (name, n_dims, dims, type, offset)
  - mmap によるテンソルデータアクセス (ゼロコピー)
  - Q4_K / Q8_0 / F16 / F32 の型定義

- [ ] **Step 1.2**: `LocalAIAgent/LLM/SwiftLLM/BPETokenizer.swift` — BPE トークナイザー
  - GGUF メタデータから vocab (token -> id) と merges をロード
  - `tokenizer.ggml.tokens`, `tokenizer.ggml.scores`, `tokenizer.ggml.merges` キーから構築
  - Pre-tokenization: UTF-8 bytes → base tokens
  - BPE merge ループ (priority queue ベース)
  - Special token handling (`<|im_start|>`, `<|im_end|>`, `<|endoftext|>`)
  - `encode(String) -> [Int32]` / `decode([Int32]) -> String`

- [ ] **Step 1.3**: テスト — `LocalAIAgentTests/SwiftLLMTests/GGUFParserTests.swift`
  - 小さなテスト用 GGUF ヘッダーのバイナリ手動構築 → パース検証
  - メタデータ型の全パターンテスト
  - BPE encode/decode ラウンドトリップテスト

### Phase 2: Transformer — CPU 実装 (推定: 大)

- [ ] **Step 2.1**: `LocalAIAgent/LLM/SwiftLLM/Tensor.swift` — テンソル型
  - `Tensor` struct: shape, strides, data (UnsafeBufferPointer<Float>)
  - 基本操作: reshape, transpose, contiguous
  - Accelerate.framework 連携 (vDSP, BLAS)

- [ ] **Step 2.2**: `LocalAIAgent/LLM/SwiftLLM/Dequantize.swift` — 量子化解除
  - Q4_K block 構造体 (d: Float16, dmin: Float16, scales: [12]UInt8, qs: [128]UInt8)
  - Q4_K → Float32 dequantize (Accelerate 使用)
  - Q8_0 → Float32 dequantize
  - F16 → Float32 変換

- [ ] **Step 2.3**: `LocalAIAgent/LLM/SwiftLLM/Transformer.swift` — Transformer 推論
  - `QwenConfig` struct (GGUF メタデータから構築)
  - `TransformerWeights` struct (GGUF テンソルマッピング)
  - `RMSNorm(x, weight, eps)` — vDSP で高速化
  - `RoPE(q, k, positions, theta)` — 回転位置エンコーディング
  - `Attention(q, k, v, mask)` — GQA (16 heads, 8 KV heads)
  - `SwiGLU(gate, up)` — gate * silu(up)
  - `TransformerBlock.forward(x, pos, kvCache)` — 1レイヤー分
  - `Transformer.forward(tokens, pos) -> logits` — 全28レイヤー
  - KV Cache 管理 (per-layer, growing buffer)

- [ ] **Step 2.4**: テスト — `LocalAIAgentTests/SwiftLLMTests/TransformerTests.swift`
  - RMSNorm の数値検証 (既知入力 → 期待出力)
  - RoPE の回転角度検証
  - Attention の mask 適用検証
  - SwiGLU の活性化検証
  - 単一レイヤー forward の shape 検証

### Phase 3: Metal GPU アクセラレーション (推定: 大)

- [ ] **Step 3.1**: `LocalAIAgent/LLM/SwiftLLM/MetalShaders.metal` — Metal compute shaders
  - `dequantize_q4_k` — Q4_K → Float threadgroup 単位
  - `matmul_f32` — 汎用行列乗算 (tilegroup shared memory)
  - `matmul_q4k_f32` — 量子化行列 x Float ベクトル (fused dequant + matmul)
  - `rms_norm` — RMSNorm kernel
  - `rope_rotary` — RoPE kernel
  - `attention_scores` — QK^T / sqrt(d) + mask
  - `attention_softmax` — 行ごと softmax
  - `attention_output` — softmax(scores) @ V
  - `silu_elementwise` — SiLU 活性化
  - `elementwise_mul` — gate * up

- [ ] **Step 3.2**: `LocalAIAgent/LLM/SwiftLLM/MetalEngine.swift` — Metal 計算エンジン
  - `MTLDevice` / `MTLCommandQueue` 管理
  - Pipeline State キャッシュ (shader 名 → MTLComputePipelineState)
  - Metal Buffer プール (再利用で alloc 削減)
  - `metalMatmul(A, B, M, N, K)` — GPU matmul dispatch
  - `metalDequantize(quantized, output, type, count)` — GPU dequant dispatch
  - テンソルの CPU ↔ GPU 転送最小化 (weights は GPU 常駐)

- [ ] **Step 3.3**: `LocalAIAgent/LLM/SwiftLLM/Transformer.swift` 更新 — Metal パス統合
  - CPU / GPU 自動切替 (Metal 利用可能時は GPU パス)
  - Weights を MTLBuffer として mmap → GPU に常駐
  - KV Cache を MTLBuffer で管理
  - Forward pass 全体を Metal command buffer で実行

- [ ] **Step 3.4**: テスト — CPU vs Metal 出力一致検証
  - 同一入力で CPU / Metal forward → logits 比較 (tolerance 1e-3)
  - matmul 精度テスト (小行列で exact 検証)
  - dequantize 精度テスト (Q4_K block 手動計算と比較)

### Phase 4: Sampling + 統合 (推定: 中)

- [ ] **Step 4.1**: `LocalAIAgent/LLM/SwiftLLM/Sampler.swift` — サンプリング
  - Temperature scaling
  - Top-K filtering
  - Top-P (nucleus) sampling
  - Min-P filtering
  - Repetition penalty
  - Greedy (temperature ≈ 0)
  - `sample(logits: [Float], settings: ModelSettings) -> Int32`

- [ ] **Step 4.2**: `LocalAIAgent/LLM/SwiftInference.swift` — 統合推論クラス
  - `@MainActor final class SwiftInference: ObservableObject`
  - `LlamaInference` と同一の Published プロパティ
  - `loadModel(from: URL)` — GGUF parse → weights load → Metal setup
  - `generate(prompt:settings:stopSequences:onToken:)` — 既存インターフェース準拠
  - `formatChatPrompt(messages:systemPrompt:enableThinking:)` — ChatML
  - `unload()` — Metal buffer 解放 + メモリクリア
  - `CoreMLInference.swift` に SwiftInference バックエンド追加

- [ ] **Step 4.3**: テスト — End-to-End 推論テスト
  - Qwen3-0.6B GGUF ロード → "Hello" プロンプト → トークン生成確認
  - ストリーミング出力の UTF-8 整合性
  - EOS トークン検出による停止
  - Stop sequence による停止
  - メモリリーク検証 (Instruments)

### Phase 5: 精度検証 + パフォーマンス最適化 (推定: 中)

- [ ] **Step 5.1**: 精度検証
  - llama.cpp 出力との比較 (同一プロンプト、temperature=0 で deterministic)
  - 最初の 100 トークンの完全一致検証
  - Perplexity 測定 (WikiText-2 サブセット)
  - 日本語出力品質の定性評価

- [ ] **Step 5.2**: パフォーマンス最適化
  - **Prompt processing (prefill)**: バッチ matmul でトークン並列処理
  - **Token generation (decode)**: 1トークンずつだが matmul を Metal で高速化
  - **KV Cache**: Q8_0 量子化 KV Cache (メモリ帯域削減)
  - **Weight loading**: mmap + MTLBuffer.makeBuffer(bytesNoCopy:) でゼロコピー GPU 転送
  - **Flash Attention**: Metal shader で fused attention (メモリ帯域最適)
  - **Speculative decoding**: 将来的な拡張ポイント (2モデル必要なので後回し)

- [ ] **Step 5.3**: ベンチマーク
  - Prefill speed: tokens/sec (prompt 処理)
  - Decode speed: tokens/sec (生成)
  - Memory footprint: peak RSS
  - Time to first token (TTFT)
  - llama.cpp Metal vs SwiftInference Metal の比較表作成
  - デバイス別ベンチマーク (iPhone 15 Pro / iPhone 16 / Mac)

---

## ファイル配置

```
LocalAIAgent/LLM/
├── SwiftLLM/                          # 新規ディレクトリ
│   ├── GGUFParser.swift               # GGUF バイナリパーサー
│   ├── BPETokenizer.swift             # BPE トークナイザー
│   ├── Tensor.swift                   # テンソル型 + Accelerate ops
│   ├── Dequantize.swift               # Q4_K/Q8_0 dequantization
│   ├── Transformer.swift              # Qwen3 Transformer 実装
│   ├── MetalEngine.swift              # Metal compute 管理
│   ├── MetalShaders.metal             # GPU compute shaders
│   └── Sampler.swift                  # Token sampling
├── SwiftInference.swift               # 統合推論クラス (既存と同一 IF)
├── LlamaInference.swift               # 既存 (Phase 5 完了後に deprecate)
├── MLXInference.swift                 # 既存
├── CoreMLInference.swift              # 既存 (SwiftInference 追加)
├── Tokenizer.swift                    # 既存 (SwiftLLM 版に段階的移行)
└── StreamingDecoder.swift             # 既存 (再利用)

LocalAIAgentTests/
├── SwiftLLMTests/                     # 新規テストディレクトリ
│   ├── GGUFParserTests.swift
│   ├── BPETokenizerTests.swift
│   ├── TransformerTests.swift
│   ├── MetalEngineTests.swift
│   ├── SamplerTests.swift
│   └── SwiftInferenceTests.swift      # E2E テスト
└── ...既存テスト
```

---

## テスト方針

### ユニットテスト (各Phase完了時)
1. **GGUFParser**: ヘッダーパース、メタデータ型網羅、テンソル情報抽出
2. **BPETokenizer**: encode/decode ラウンドトリップ、special tokens、日本語、空文字列
3. **Transformer ops**: RMSNorm/RoPE/Attention/SwiGLU の数値検証 (tolerance 1e-5)
4. **Metal shaders**: CPU 実装との出力比較 (tolerance 1e-3, float16 精度考慮)
5. **Sampler**: temperature=0 で greedy 一致、top-k/top-p の分布検証
6. **E2E**: GGUF ロード → 推論 → 期待テキスト生成

### 統合テスト
- `CoreMLInference` 経由での SwiftInference バックエンド切替
- ChatML フォーマット → 推論 → ストリーミング出力
- メモリ上限テスト (iOS メモリ警告時の graceful degradation)

### パフォーマンステスト
- `XCTMetric` による tokens/sec 測定
- Instruments でメモリプロファイリング
- llama.cpp とのA/Bベンチマーク

---

## リスク

1. **精度劣化**: Q4_K dequantization の実装ミスで推論品質が低下する可能性
   - 対策: llama.cpp の Q4_K 実装をリファレンスとして逐次検証
2. **Metal shader のデバイス互換性**: A15/A16/A17/A18 で挙動差がある可能性
   - 対策: threadgroup サイズを保守的に設定、デバイス別テスト
3. **パフォーマンス**: llama.cpp は10年以上の最適化があり、初期実装で同等速度は困難
   - 対策: まず正確性を確保し、段階的に Metal 最適化を積む
4. **GGUF 仕様変更**: ggml が GGUF v4 等をリリースした場合の追従
   - 対策: v3 に固定し、必要時のみアップグレード
5. **メモリ**: mmap + Metal buffer の二重確保で OOM リスク
   - 対策: Metal の `makeBuffer(bytesNoCopy:)` でゼロコピー、mmap は read-only

---

## 完了条件

- [ ] Qwen3-0.6B Q4_K GGUF を純 Swift + Metal でロードし推論できる
- [ ] llama.cpp と同一プロンプト (temperature=0) で最初の50トークンが一致
- [ ] Decode speed が llama.cpp Metal の 70% 以上 (iPhone 15 Pro 基準)
- [ ] Prefill speed が llama.cpp Metal の 50% 以上
- [ ] メモリ使用量が llama.cpp の 1.2 倍以内
- [ ] 全ユニットテストが pass
- [ ] `CoreMLInference` から SwiftInference バックエンドとして利用可能
- [ ] `Frameworks/llama.xcframework` を削除してもビルドが通る (最終目標)
