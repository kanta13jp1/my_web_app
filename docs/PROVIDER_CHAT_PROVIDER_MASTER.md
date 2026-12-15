# provider.chat プロバイダマスタ（全社棚卸し）

Issue #6941（親 #6753「ai-hub provider.chat 全対応」）の成果物。あわせて #6980（Phase 4 残社棚卸し）の範囲（残社リストと実装優先順位）も本マスタに統合した。

調査日: 2026-12-13 / 対象: main ブランチ

## 概要

- 全対象社のマスタは AI大学プロバイダーレジストリ `lib/models/ai_provider_registry.dart` の **221 社**（2026-04-24 時点の 182 社から増加。親 Issue 作成時点の「78 社」は当時の数）。
- `provider.chat` 実装済みは ai-hub Edge Function の `PROVIDER_CONFIGS`（`supabase/functions/ai-hub/index.ts`）に定義された **41 config / 40 社**（`google_flash_lite` は Google のバリアント、`liquid` はレジストリの `liquid_ai` に対応）。
- **残社は 181 社**。本書の「残社マスタ」がその確定リストである。
- 認証方式は全社とも Supabase Secrets の API キー方式。実装済み 40 社は Bearer（OpenAI 互換）が大半で、Anthropic は `x-api-key` ヘッダ、Google はクエリパラメータ `?key=` の特殊分岐。未実装社でキー名が確定しているのは 6 社のみで、他は未確定（要調査）。
- レジストリ側のステータス（implemented 4 / apiKeyRequired 42 / paidPlanRequired 1 / notImplemented 174）は EF 実装実態と乖離している（例: EF で chat 実装済みの 35 社がレジストリでは apiKeyRequired のまま）。本書では EF 実装有無を正とし、レジストリステータスは参考として併記する。

## 実装済み（provider.chat / 41 config・40 社）

| provider id | 社名 | 認証方式 | Secret 名 | 既定モデル | レジストリ状態 |
|---|---|---|---|---|---|
| `openai` | OpenAI | APIキー（Bearer方式・OpenAI互換） | `OPENAI_API_KEY` | `gpt-4o-mini` | implemented |
| `x` | xAI Grok | APIキー（Bearer方式・OpenAI互換） | `XAI_API_KEY` | `grok-4-1-fast-non-reasoning` | apiKeyRequired |
| `deepseek` | DeepSeek | APIキー（Bearer方式・OpenAI互換） | `DEEPSEEK_API_KEY` | `deepseek-v4-flash` | apiKeyRequired |
| `groq` | Groq | APIキー（Bearer方式・OpenAI互換） | `GROQ_API_KEY` | `llama-3.3-70b-versatile` | implemented |
| `sambanova` | SambaNova | APIキー（Bearer方式・OpenAI互換） | `SAMBANOVA_API_KEY` | `Meta-Llama-3.3-70B-Instruct` | apiKeyRequired |
| `openrouter` | OpenRouter | APIキー（Bearer方式・OpenAI互換） | `OPENROUTER_API_KEY` | `openai/gpt-4o-mini` | apiKeyRequired |
| `arcee_ai` | Arcee AI Trinity | APIキー（Bearer方式・OpenAI互換） | `ARCEE_API_KEY` | `trinity-mini` | apiKeyRequired |
| `fireworks_ai` | Fireworks AI | APIキー（Bearer方式・OpenAI互換） | `FIREWORKS_API_KEY` | `accounts/fireworks/models/llama-v3p3-70b-instruct` | apiKeyRequired |
| `together_ai` | Together AI | APIキー（Bearer方式・OpenAI互換） | `TOGETHER_API_KEY` | `meta-llama/Llama-3.3-70B-Instruct-Turbo` | apiKeyRequired |
| `mistral` | Mistral AI | APIキー（Bearer方式・OpenAI互換） | `MISTRAL_API_KEY` | `mistral-small-latest` | apiKeyRequired |
| `perplexity` | Perplexity | APIキー（Bearer方式・OpenAI互換） | `PERPLEXITY_API_KEY` | `sonar` | apiKeyRequired |
| `cohere` | Cohere | APIキー（Bearer方式・独自ボディ） | `COHERE_API_KEY` | `command-r-plus-08-2024` | apiKeyRequired |
| `anthropic` | Anthropic Claude | APIキー（x-api-key ヘッダ） | `ANTHROPIC_API_KEY` | `claude-haiku-4-5-20251001` | implemented |
| `google` | Google Gemini | APIキー（クエリパラメータ） | `GEMINI_API_KEY` | `gemini-4-hydrogen` | implemented |
| `google_flash_lite` | Google Gemini 4 Hydrogen | APIキー（クエリパラメータ） | `GEMINI_API_KEY` | `gemini-4-hydrogen` | レジストリ未登録 |
| `cerebras` | Cerebras | APIキー（Bearer方式・OpenAI互換） | `CEREBRAS_API_KEY` | `llama-3.3-70b` | apiKeyRequired |
| `nvidia` | NVIDIA NIM | APIキー（Bearer方式・OpenAI互換） | `NVIDIA_API_KEY` | `meta/llama-3.1-70b-instruct` | apiKeyRequired |
| `moonshot` | Moonshot (Kimi) | APIキー（Bearer方式・OpenAI互換） | `MOONSHOT_API_KEY` | `moonshot-v1-8k` | apiKeyRequired |
| `ai21` | AI21 Jamba | APIキー（Bearer方式・OpenAI互換） | `AI21_API_KEY` | `jamba-1.5-mini` | apiKeyRequired |
| `zhipu` | Zhipu AI (GLM) | APIキー（Bearer方式・OpenAI互換） | `ZHIPU_API_KEY` | `glm-4-flash` | apiKeyRequired |
| `qwen` | Alibaba Qwen | APIキー（Bearer方式・OpenAI互換） | `DASHSCOPE_API_KEY` | `qwen-plus` | apiKeyRequired |
| `inflection` | Inflection Pi | APIキー（Bearer方式・OpenAI互換） | `INFLECTION_API_KEY` | `inflection_3_pi` | apiKeyRequired |
| `allenai` | Allen AI (OLMo) | APIキー（Bearer方式・OpenAI互換） | `ALLENAI_API_KEY` | `allenai/OLMo-2-0325-32B-Instruct` | apiKeyRequired |
| `huggingface` | Hugging Face | APIキー（Bearer方式・OpenAI互換） | `HUGGINGFACE_TOKEN` | `meta-llama/Llama-3.3-70B-Instruct` | apiKeyRequired |
| `minimax` | MiniMax | APIキー（Bearer方式・OpenAI互換） | `MINIMAX_API_KEY` | `MiniMax-Text-01` | apiKeyRequired |
| `reka` | Reka AI | APIキー（Bearer方式・OpenAI互換） | `REKA_API_KEY` | `reka-flash-3` | apiKeyRequired |
| `writer` | Writer Palmyra | APIキー（Bearer方式・OpenAI互換） | `WRITER_API_KEY` | `palmyra-x5` | apiKeyRequired |
| `meta` | Meta Llama | APIキー（Bearer方式・OpenAI互換） | `LLAMA_API_KEY` | `Llama-4-Scout-17B-16E-Instruct` | apiKeyRequired |
| `nebius` | Nebius AI Studio | APIキー（Bearer方式・OpenAI互換） | `NEBIUS_API_KEY` | `meta-llama/Llama-3.3-70B-Instruct` | apiKeyRequired |
| `replicate` | Replicate | APIキー（Bearer方式・OpenAI互換） | `REPLICATE_API_TOKEN` | `meta/llama-4-scout-instruct` | apiKeyRequired |
| `coze` | Coze (ByteDance) | APIキー（Bearer方式・OpenAI互換） | `COZE_API_KEY` | `gpt-4o` | apiKeyRequired |
| `deepinfra` | DeepInfra | APIキー（Bearer方式・OpenAI互換） | `DEEPINFRA_API_KEY` | `meta-llama/Meta-Llama-3.1-70B-Instruct-Turbo` | apiKeyRequired |
| `liquid` | Liquid AI | APIキー（Bearer方式・OpenAI互換） | `LIQUID_API_KEY` | `liquid/lfm-40b` | apiKeyRequired |
| `siliconflow` | SiliconFlow | APIキー（Bearer方式・OpenAI互換） | `SILICONFLOW_API_KEY` | `Qwen/Qwen2.5-72B-Instruct` | apiKeyRequired |
| `novita_ai` | Novita AI | APIキー（Bearer方式・OpenAI互換） | `NOVITA_API_KEY` | `meta-llama/llama-3.1-70b-instruct` | apiKeyRequired |
| `atlas_cloud` | Atlas Cloud | APIキー（Bearer方式・OpenAI互換） | `ATLAS_CLOUD_API_KEY` | `deepseek-v3` | apiKeyRequired |
| `gmi_cloud` | GMI Cloud | APIキー（Bearer方式・OpenAI互換） | `GMI_CLOUD_API_KEY` | `deepseek-v3.2` | apiKeyRequired |
| `inworld` | Inworld AI | APIキー（Bearer方式・OpenAI互換） | `INWORLD_API_KEY` | `gpt-4o-mini` | apiKeyRequired |
| `hyperbolic` | Hyperbolic Labs | APIキー（Bearer方式・OpenAI互換） | `HYPERBOLIC_API_KEY` | `meta-llama/Meta-Llama-3.3-70B-Instruct` | apiKeyRequired |
| `anyscale` | Anyscale | APIキー（Bearer方式・OpenAI互換） | `ANYSCALE_API_KEY` | `meta-llama/Meta-Llama-3.1-70B-Instruct` | apiKeyRequired |
| `cerebrium` | Cerebrium | APIキー（Bearer方式・OpenAI互換） | `CEREBRIUM_API_KEY` | `meta-llama/Llama-3.3-70B-Instruct` | apiKeyRequired |

## 残社マスタ（181 社）

分類はレジストリの entryPoint / note の記述に基づく自動分類であり、「その他・要確認」はコード上の記述だけでは種別を確定できないもの。優先順位の定義:

- **P1**: 別アクション経由で既に統合済み（entryPoint が実在の EF アクションを指す）。chat 連携の追加が最も近い。
- **P2**: 画像系（Phase 3 / #6810 の対象社）。
- **P3**: LLM 系（公開 API 前提。OpenAI 互換なら PROVIDER_CONFIGS 追加のみで実装可能）。
- **P4**: 音声・動画・データ・推論基盤系（chat 以外のモダリティが主）。
- **P5**: その他・要確認、参考（プロバイダではない）、商談ベース・API 未公開を含む。

| 優先順位 | provider id | 社名 | 分類 | レジストリ状態 | 認証方式 / Secret 名 | 備考（entryPoint / note） |
|---|---|---|---|---|---|---|
| P1 | `elevenlabs` | ElevenLabs | 音声系 | paidPlanRequired | APIキー / `ELEVENLABS_API_KEY` | ai-hub:voice.tts Free tier は library voice 不可。現在 Web Speech API へ自動フォールバック |
| P1 | `harvey` | Harvey | その他・要確認 | apiKeyRequired | APIキー / `HARVEY_API_KEY` | tools-hub:legal.harvey.complete 法務・コンプライアンス画面の Harvey タブから法律AIレビューを実行 |
| P1 | `hedra` | Hedra | 画像系 | apiKeyRequired | APIキー / `HEDRA_API_KEY` | ai-assistant:assistant_video_reply / ai-hub:my_agent.chat(video) 会話テキストをアバター動画へ昇格。画像添付時は avatarImage として利用。 |
| P1 | `manus` | Manus | その他・要確認 | apiKeyRequired | APIキー / `MANUS_API_KEY` | ai-hub:my_agent.chat(provider=manus) / /agent-org: Manus-like autopilot AI組織OSで目的を要件整理/KGI設計/主担当案/専門レビュー/CEO確認へ自動分解し、部門タ |
| P2 | `runware` | Runware | 画像系 | apiKeyRequired | APIキー / `RUNWARE_API_KEY` | (未実装 — 統一推論API・Sonic Engine) |
| P2 | `stability` | Stability AI | 画像系 | apiKeyRequired | APIキー / `STABILITY_API_KEY` | (未実装 — Stable Diffusion) |
| P3 | `apple` | Apple Intelligence | LLM系 | notImplemented | 未確定 | 公式 API なし |
| P3 | `baichuan` | Baichuan AI | LLM系 | notImplemented | 未確定 | (未実装 — 医療 AI 特化) 百川智能・医療 AI 特化の中国 LLM (Baichuan2-Med) |
| P3 | `decart` | Decart | LLM系 | notImplemented | 未確定 | (未実装 — Oasis / MirageLSD API) |
| P3 | `glean` | Glean | LLM系 | notImplemented | 未確定 | (未実装 — Enterprise SaaS / Agents API・MCP Server・法人契約必須) |
| P3 | `goodfire` | Goodfire | LLM系 | notImplemented | 未確定 | (未実装 — Ember API / interpretability platform) |
| P3 | `hume_ai` | Hume AI | LLM系 | notImplemented | 未確定 | (未実装 — EVI WebSocket / Expression Measurement API・非OpenAI互換) |
| P3 | `imbue` | Imbue | LLM系 | notImplemented | 未確定 | (未実装 — 推論特化 LLM / CARBS OSS) 推論特化 70B 自社訓練 + CARBS コスト認識 HPO OSS 公開 |
| P3 | `krutrim` | Krutrim AI | LLM系 | notImplemented | 未確定 | (未実装 — Krutrim Cloud API) インド発・22言語対応の AI ユニコーン (Ola 創業者 Bhavish Aggarwal) |
| P3 | `magic_ai` | Magic AI | LLM系 | notImplemented | 未確定 | (未実装 — research preview のみ・production API 未公開) |
| P3 | `midjourney` | Midjourney | LLM系 | notImplemented | 未確定 | 公式 API なし (Discord 経由のみ) |
| P3 | `moondream` | Moondream VLM | LLM系 | notImplemented | 未確定 | (未実装 — 軽量 VLM 9B MoE・Apache 2.0) |
| P3 | `physical_intelligence` | Physical Intelligence | LLM系 | notImplemented | 未確定 | (未実装 — π-0 / π-0.5 VLA ロボット基盤モデル) Sergey Levine 共同創業 / π-0 OSS VLA / \$400M + \$600M / \$11B 交渉中 |
| P3 | `pleias` | Pleias | LLM系 | notImplemented | 未確定 | (未実装 — Common Corpus / EU AI Act 準拠 OSS) Common Corpus 2T トークン / Apache 2.0 / EU AI Act 対応・引用ネイティブ LLM |
| P3 | `prime_intellect` | Prime Intellect | LLM系 | notImplemented | 未確定 | (未実装 — INTELLECT-1 分散学習 / P2P AI) 分散学習プロトコル INTELLECT-1 で 10B 規模モデルを P2P ネットワーク訓練 |
| P3 | `rakuten_ai` | Rakuten AI 3.0 | LLM系 | notImplemented | 未確定 | (未実装 — 700B MoE 日本最大級・Apache 2.0) HuggingFace無料・Rakuten AI Gateway商談ベース |
| P3 | `snorkel_ai` | Snorkel AI | LLM系 | notImplemented | 未確定 | (未実装 — Weak Supervision / Data-Centric AI) Alex Ratner / Stanford DAWN lab 発 / 弱教師あり学習で LLM 学習データ効率化 |
| P3 | `stepfun` | StepFun | LLM系 | notImplemented | 未確定 | (未実装 — Step-2 MoE API) 阶跃星辰・MoE 196B/11B activated・256K context・中国フロンティア |
| P3 | `thinking_machines` | Thinking Machines Lab | LLM系 | notImplemented | 未確定 | (未実装 — Tinker fine-tune API / Mira Murati 創業) Mira Murati (ex-OpenAI CTO) + John Schulman 創業 / \$2B seed / Tinker API |
| P4 | `baseten` | Baseten | 推論基盤系 | notImplemented | 未確定 | https://www.baseten.co/ 本番向け AI モデルデプロイメント基盤 (Truss + GPU autoscale) |
| P4 | `cartesia` | Cartesia AI | 音声系 | notImplemented | 未確定 | (未実装 — Sonic 超低遅延 TTS) 状態空間モデル (SSM) で実現する超低遅延リアルタイム TTS |
| P4 | `contextual_ai` | Contextual AI | データ・RAG系 | notImplemented | 未確定 | (未実装 — RAG 2.0 / Agent Composer) RAG 発明者 Douwe Kiela 創業 / RAG 2.0 end-to-end + GLM FACTS SOTA |
| P4 | `coreweave` | CoreWeave | 推論基盤系 | notImplemented | 未確定 | (未実装 — GPU クラウド・K8s デプロイ前提・Inworld Router 経由で chat 可能) |
| P4 | `deepgram` | Deepgram | 音声系 | notImplemented | 未確定 | (未実装 — STT/TTS/Voice Agent API) 音声 AI 特化プロバイダー (Nova-2 STT 最速級・MediaRecorder→base64 統合可) |
| P4 | `descript` | Descript | 音声系 | notImplemented | 未確定 | (未実装 — テキスト編集型 AV エディタ API) テキスト編集で動画・音声を操る AI クリエイティブツール |
| P4 | `did` | D-ID | 動画系 | notImplemented | 未確定 | (未実装 — リアルタイムアバター動画 API) リアルタイム AI アバター動画生成プラットフォーム |
| P4 | `exa` | Exa | データ・RAG系 | notImplemented | 未確定 | (未実装 — Neural Web Search API) ニューラル検索特化 API (LLM 向け Web 検索・意味的類似検索) |
| P4 | `fal_ai` | fal.ai | 音声系 | notImplemented | 未確定 | (未実装 — 1000+モデル統合・画像/動画/音声/3D マルチモーダル) |
| P4 | `fish_audio` | Fish Audio | 音声系 | notImplemented | 未確定 | (未実装 — TTS 専業 70+言語・リアルタイムストリーミング) |
| P4 | `jina_ai` | Jina AI | データ・RAG系 | notImplemented | 未確定 | (未実装 — Embeddings v3 / Reader API) |
| P4 | `kyutai` | Kyutai | 音声系 | notImplemented | 未確定 | (未実装 — Moshi full-duplex voice / CC-BY 4.0) フランス AI 研究所 / Moshi リアルタイム音声対話 + Helium-1 / 完全 OSS |
| P4 | `lambda_labs` | Lambda Labs | 推論基盤系 | notImplemented | 未確定 | (未実装 — Inference API は wind-down 中・GPU 直接賃貸が今後の主軸) |
| P4 | `lightning_ai` | Lightning AI | 推論基盤系 | notImplemented | 未確定 | (未実装 — Lightning Cloud / PyTorch Lightning) PyTorch Lightning 開発チームのクラウド AI 開発環境 |
| P4 | `lightricks` | Lightricks LTX-2 | 音声系 | notImplemented | 未確定 | (未実装 — 4K 音声+映像 OSS・REST/Fal/Replicate) Compute-second 課金。Free 800 クレジット |
| P4 | `pinecone` | Pinecone | データ・RAG系 | notImplemented | 未確定 | (未実装 — RAG 用ベクター DB) RAG・セマンティック検索に特化したクラウドネイティブベクター DB |
| P4 | `play_ht` | PlayHT | 音声系 | notImplemented | 未確定 | (未実装 — Voice cloning + TTS API) 音声クローニング × 超低遅延 TTS の老舗プラットフォーム |
| P4 | `predibase` | Predibase | 推論基盤系 | notImplemented | 未確定 | (未実装 — LoRAX / 1 GPU で 1000+ アダプター) LoRA ファインチューニングを民主化する LLM 開発プラットフォーム |
| P4 | `qdrant` | Qdrant | データ・RAG系 | notImplemented | 未確定 | (未実装 — Rust 製 OSS ベクター DB) ハイパフォーマンス・ベクター DB・セルフホスト可・ゼロコスト |
| P4 | `roboflow` | Roboflow | 推論基盤系 | notImplemented | 未確定 | (未実装 — CV プラットフォーム / YOLO/SAM 統合) コンピュータビジョン AI の開発・デプロイ統合プラットフォーム (Universe 100,000+ データセット) |
| P4 | `synthesia` | Synthesia | 動画系 | notImplemented | 未確定 | (未実装 — エンタープライズ AI 動画 API) 230+ アバター × 140言語のエンタープライズ AI 動画プラットフォーム |
| P4 | `tavus` | Tavus | 動画系 | notImplemented | 未確定 | (未実装 — 会話型ビデオ AI API) パーソナライズ AI 動画生成 & 会話型ビデオ AI |
| P5 | `01ai` | 01.AI | その他・要確認 | apiKeyRequired | 未確定 |  |
| P5 | `adept` | Adept | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `adobe-firefly` | Adobe Firefly | その他・要確認 | notImplemented | 未確定 | https://firefly.adobe.com/ |
| P5 | `adobe_firefly` | Adobe Firefly | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `agno` | Agno (旧 phidata) | その他・要確認 | notImplemented | 未確定 | https://www.agno.com/ |
| P5 | `aider` | Aider | その他・要確認 | notImplemented | 未確定 | https://aider.chat/ |
| P5 | `aiva` | AIVA | その他・要確認 | notImplemented | 未確定 | https://www.aiva.ai/ |
| P5 | `aleph_alpha` | Aleph Alpha | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `amazon` | Amazon Bedrock | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `amazon_bedrock` | Amazon Bedrock | その他・要確認 | notImplemented | 未確定 | https://aws.amazon.com/bedrock/ |
| P5 | `argilla` | Argilla | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — LLM アノテーション OSS) LLM 学習データのアノテーション・品質管理 OSS (RLHF/SFT・HF 統合) |
| P5 | `arize_ai` | Arize AI | その他・要確認 | notImplemented | 未確定 | https://arize.com/ |
| P5 | `assemblyai` | AssemblyAI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `autogen` | AutoGen | その他・要確認 | notImplemented | 未確定 | https://microsoft.github.io/autogen/ |
| P5 | `azure_openai` | Azure OpenAI | その他・要確認 | notImplemented | 未確定 | https://azure.microsoft.com/ja-jp/products/ai-services/openai-service |
| P5 | `baidu` | Baidu ERNIE | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `beatoven_ai` | Beatoven.ai | その他・要確認 | notImplemented | 未確定 | https://www.beatoven.ai/ |
| P5 | `beautiful-ai` | Beautiful.ai | その他・要確認 | notImplemented | 未確定 | https://www.beautiful.ai/ |
| P5 | `black_forest_labs` | Black Forest Labs (FLUX) | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `bolt_new` | Bolt.new | その他・要確認 | notImplemented | 未確定 | https://bolt.new/ |
| P5 | `braintrust` | Braintrust | その他・要確認 | notImplemented | 未確定 | https://www.braintrust.dev |
| P5 | `browserbase` | Browserbase | その他・要確認 | notImplemented | 未確定 | https://www.browserbase.com/ |
| P5 | `bytedance` | ByteDance Doubao | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `canva-ai` | Canva AI | その他・要確認 | notImplemented | 未確定 | https://www.canva.com/ai/ |
| P5 | `character_ai` | Character.AI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `chroma` | Chroma | その他・要確認 | notImplemented | 未確定 | https://www.trychroma.com/ |
| P5 | `codeium` | Codeium | その他・要確認 | notImplemented | 未確定 | https://codeium.com/ |
| P5 | `cognition` | Cognition (Devin) | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `comet_ml` | Comet ML | その他・要確認 | notImplemented | 未確定 | https://www.comet.com/ |
| P5 | `composio` | Composio | その他・要確認 | notImplemented | 未確定 | https://composio.dev/ |
| P5 | `confident_ai` | Confident AI | その他・要確認 | notImplemented | 未確定 | https://www.confident-ai.com/ |
| P5 | `continue_dev` | Continue.dev | その他・要確認 | notImplemented | 未確定 | https://docs.continue.dev/ |
| P5 | `coqui_ai` | Coqui | その他・要確認 | notImplemented | 未確定 | https://coqui.ai/ |
| P5 | `core` | Core | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `crewai` | CrewAI | その他・要確認 | notImplemented | 未確定 | https://crewai.com/ |
| P5 | `cursor` | Cursor | その他・要確認 | notImplemented | 未確定 | https://www.cursor.com/ |
| P5 | `databricks` | Databricks | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `dify` | Dify | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — ノーコード LLM ワークフロービルダー) ノーコードで LLM アプリを構築する OSS (GitHub ★80,000+) |
| P5 | `dspy` | DSPy | その他・要確認 | notImplemented | 未確定 | https://dspy.ai/ |
| P5 | `dust` | Dust | その他・要確認 | notImplemented | 未確定 | https://dust.tt/ |
| P5 | `e2b` | E2B | その他・要確認 | notImplemented | 未確定 | https://e2b.dev/ |
| P5 | `falcon_tii` | Falcon (TII) | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `figure_ai` | Figure AI | その他・要確認 | notImplemented | 未確定 | (未実装 — Figure 03 人型ロボット / Helix VLA) Brett Adcock 創業 / Helix VLA 自社化 + BMW 工場 / \$1.9B 累計 / \$39B valuation |
| P5 | `firecrawl` | Firecrawl | その他・要確認 | notImplemented | 未確定 | https://firecrawl.dev/ |
| P5 | `fireflies-ai` | Fireflies.ai | その他・要確認 | notImplemented | 未確定 | https://fireflies.ai/ |
| P5 | `flowise` | Flowise | その他・要確認 | notImplemented | 未確定 | https://flowiseai.com/ |
| P5 | `framer-ai` | Framer AI | その他・要確認 | notImplemented | 未確定 | https://www.framer.com/ai/ |
| P5 | `galileo` | Galileo AI | その他・要確認 | notImplemented | 未確定 | https://galileo.ai/ |
| P5 | `gamma_app` | Gamma | その他・要確認 | notImplemented | 未確定 | https://gamma.app/ |
| P5 | `gong` | Gong | その他・要確認 | notImplemented | 未確定 | https://www.gong.io/ |
| P5 | `hailuo` | Hailuo AI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `haize_labs` | Haize Labs | その他・要確認 | notImplemented | 未確定 | (未実装 — AI 安全性評価 / Red-Teaming) "Moody\'s for AI" / AI リスク自動評価 (ACG・Cascade・Sphynx) / Harvard trio |
| P5 | `haystack` | Haystack (deepset) | その他・要確認 | notImplemented | 未確定 | https://haystack.deepset.ai/ |
| P5 | `heygen` | HeyGen | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `higgsfield` | Higgsfield AI | その他・要確認 | notImplemented | 未確定 | https://higgsfield.ai/ |
| P5 | `ibm` | IBM | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `ideogram` | Ideogram | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `inception_labs` | Inception Labs | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `instructor` | Instructor | その他・要確認 | notImplemented | 未確定 | https://python.useinstructor.com/ |
| P5 | `isomorphic_labs` | Isomorphic Labs | その他・要確認 | notImplemented | 未確定 | (未実装 — AlphaFold 3 / IsoDDE 創薬 AI) Demis Hassabis Nobel 2024 / DeepMind spinout / Eli Lilly + Novartis \$3B 契約 |
| P5 | `kling` | Kling AI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `krea` | Krea | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `krisp` | Krisp | その他・要確認 | notImplemented | 未確定 | https://krisp.ai/ |
| P5 | `lalal_ai` | Lalal.ai | その他・要確認 | notImplemented | 未確定 | https://www.lalal.ai/ |
| P5 | `langchain` | LangChain | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — LLM アプリ構築フレームワーク・provider ではない) LLM アプリ構築の事実上の標準フレームワーク (LangSmith / LangGraph) |
| P5 | `langgraph` | LangGraph | その他・要確認 | notImplemented | 未確定 | https://langchain-ai.github.io/langgraph/ |
| P5 | `langsmith` | LangSmith | その他・要確認 | notImplemented | 未確定 | https://www.langchain.com/langsmith |
| P5 | `lepton` | Lepton AI | その他・要確認 | notImplemented | 未確定 | (未実装 — NVIDIA DGX Cloud Lepton) NVIDIA 傘下の超高速推論プラットフォーム (DGX Cloud 統合) |
| P5 | `litellm` | LiteLLM | その他・要確認 | notImplemented | 未確定 | https://docs.litellm.ai/ |
| P5 | `livekit` | LiveKit | その他・要確認 | notImplemented | 未確定 | https://livekit.io/ |
| P5 | `llamaindex` | LlamaIndex | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — LLM アプリ向けデータフレームワーク) LLM アプリ向けデータフレームワーク (RAG の標準ツール・LangChain と双璧) |
| P5 | `lmsys` | LMSYS | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `lovable` | Lovable | その他・要確認 | notImplemented | 未確定 | https://lovable.dev/ |
| P5 | `lovo_ai` | LOVO (Genny) | その他・要確認 | notImplemented | 未確定 | https://lovo.ai/ |
| P5 | `luma` | Luma AI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `meshy` | Meshy | その他・要確認 | notImplemented | 未確定 | https://www.meshy.ai/ |
| P5 | `microsoft` | Microsoft Copilot | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `mira_network` | Mira Network | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `modal` | Modal | その他・要確認 | notImplemented | 未確定 | https://modal.com/ |
| P5 | `modular` | Modular MAX | その他・要確認 | notImplemented | 未確定 | (未実装 — Mojo / MAX Engine) Mojo 言語 + MAX Engine による高効率推論 (Llama 3 / Mistral 対応) |
| P5 | `mubert` | Mubert | その他・要確認 | notImplemented | 未確定 | https://mubert.com/ |
| P5 | `murf_ai` | Murf | その他・要確認 | notImplemented | 未確定 | https://murf.ai/ |
| P5 | `n8n` | n8n | その他・要確認 | notImplemented | 未確定 | https://n8n.io/ |
| P5 | `naver` | Naver HyperCLOVA | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `nomic_ai` | Nomic AI | その他・要確認 | notImplemented | 未確定 | https://www.nomic.ai/ |
| P5 | `nous_research` | Nous Research | その他・要確認 | notImplemented | 未確定 | (未実装 — Hermes 4 / Psyche 分散学習) |
| P5 | `ollama` | Ollama | その他・要確認 | notImplemented | 未確定 | ローカル実行・サーバー自前運用必要 |
| P5 | `oracle` | Oracle | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `otter_ai` | Otter.ai | その他・要確認 | notImplemented | 未確定 | https://otter.ai/ |
| P5 | `oxen_ai` | Oxen AI | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — ML データ Git ライクバージョン管理) 機械学習データのための Git ライクなバージョン管理 |
| P5 | `patronus_ai` | Patronus AI | その他・要確認 | notImplemented | 未確定 | https://www.patronus.ai/ |
| P5 | `pfn` | Preferred Networks (PLaMo) | その他・要確認 | notImplemented | 未確定 | (未実装 — 100% 日本製 foundation model) エンタープライズ商談・研究者無料枠あり |
| P5 | `pika` | Pika | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `poolside` | Poolside | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `prefect` | Prefect | その他・要確認 | notImplemented | 未確定 | https://www.prefect.io |
| P5 | `prover` | Prover | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `pydantic_ai` | Pydantic AI | その他・要確認 | notImplemented | 未確定 | https://ai.pydantic.dev/ |
| P5 | `radixark` | RadixArk (SGLang) | その他・要確認 | notImplemented | 未確定 | (未実装 — SGLang ベース高効率推論) SGLang ベース・RadixAttention 最大 5x スループット改善 |
| P5 | `ragas` | Ragas | その他・要確認 | notImplemented | 未確定 | https://docs.ragas.io/ |
| P5 | `recraft` | Recraft | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `replit` | Replit | その他・要確認 | notImplemented | 未確定 | (未実装 — Agent 4 cloud IDE + 即本番 deploy) Agent 4 canvas / FY2025 \$240M (24×) / \$400M Series D Georgian / \$9B val |
| P5 | `resemble_ai` | Resemble AI | その他・要確認 | notImplemented | 未確定 | https://www.resemble.ai/ |
| P5 | `runpod` | RunPod | その他・要確認 | notImplemented | 未確定 | https://www.runpod.io/ |
| P5 | `runway` | Runway | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `sakana` | Sakana AI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `samsung` | Samsung Gauss | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `scale_ai` | Scale AI | その他・要確認 | notImplemented | 未確定 | https://scale.com/ |
| P5 | `semantic_kernel` | Semantic Kernel | その他・要確認 | notImplemented | 未確定 | https://learn.microsoft.com/ja-jp/semantic-kernel/ |
| P5 | `sierra` | Sierra | その他・要確認 | notImplemented | 未確定 | https://sierra.ai/ |
| P5 | `sierra_ai` | Sierra | その他・要確認 | notImplemented | 未確定 | (未実装 — Agentic CX SaaS / Fortune 50 顧客) Bret Taylor (OpenAI 会長) + Clay Bavor 創業 / ARR \$150M / \$10B valuation |
| P5 | `snowflake` | Snowflake | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `sora` | Sora | その他・要確認 | notImplemented | 未確定 | https://openai.com/sora |
| P5 | `soundraw` | Soundraw | その他・要確認 | notImplemented | 未確定 | https://soundraw.io/ |
| P5 | `speechify` | Speechify | その他・要確認 | notImplemented | 未確定 | https://speechify.com/ |
| P5 | `suno` | Suno | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `tabnine` | Tabnine | その他・要確認 | notImplemented | 未確定 | https://www.tabnine.com/ |
| P5 | `tavily` | Tavily | その他・要確認 | notImplemented | 未確定 | https://tavily.com/ |
| P5 | `tencent` | Tencent Hunyuan | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `tome_app` | Tome | その他・要確認 | notImplemented | 未確定 | https://tome.app/ |
| P5 | `twelve_labs` | Twelve Labs | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `udio` | Udio | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `upstage` | Upstage | その他・要確認 | notImplemented | 未確定 | https://www.upstage.ai/ |
| P5 | `v0` | v0 by Vercel | その他・要確認 | notImplemented | 未確定 | (未実装 — AI UI generator + Vercel 直結 deploy) Vercel 公式 AI UI 生成 / React + Next.js + shadcn/ui / 1 click Vercel deploy |
| P5 | `vapi` | Vapi | その他・要確認 | notImplemented | 未確定 | https://vapi.ai/ |
| P5 | `vllm` | vLLM | その他・要確認 | notImplemented | 未確定 | https://docs.vllm.ai/ |
| P5 | `voyage` | Voyage AI | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `wandb` | Weights & Biases | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — ML 実験管理・LLMOps 業界標準) ML 実験管理・モデル監視・LLMOps の業界標準 (W&B Weave LLM 評価) |
| P5 | `weave` | W&B Weave | 参考（プロバイダではない） | notImplemented | 未確定 | (参考 — LLM デバッグ・評価・改善プラットフォーム) Weights & Biases 系 LLM アプリのデバッグ・評価・改善 (Weave Trace) |
| P5 | `weaviate` | Weaviate | その他・要確認 | notImplemented | 未確定 | https://weaviate.io/ |
| P5 | `wellsaid_labs` | WellSaid Labs | その他・要確認 | notImplemented | 未確定 | https://wellsaidlabs.com/ |
| P5 | `windsurf` | Windsurf | その他・要確認 | notImplemented | 未確定 | (未実装 — Cascade agent + Supercomplete IDE) 旧 Codeium / Cascade 自律 multi-file agent + Supercomplete / SOC 2 + SAML SSO |
| P5 | `world_labs` | World Labs | その他・要確認 | notImplemented | 未確定 |  |
| P5 | `writesonic` | Writesonic | その他・要確認 | notImplemented | 未確定 | https://writesonic.com/ |
| P5 | `zapier-ai` | Zapier AI | その他・要確認 | notImplemented | 未確定 | https://zapier.com/ai |
| P5 | `zenml` | ZenML | その他・要確認 | notImplemented | 未確定 | https://zenml.io/ |

## 次のアクションへの接続

- Phase 4 実装バッチ（#6981 / #6982）は本マスタの優先順位（P1 → P3 の順）を入力として着手する。
- 画像系 2 社（stability / runware）は Phase 3（#6987 / #6988）と重なるため、実装は Phase 3 側で一元化する。
- レジストリステータスと EF 実装実態の乖離（35 社分）は、レジストリ更新の別タスクで解消するのが望ましい。
