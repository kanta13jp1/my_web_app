---
title: "Flutter製Windowsアプリ「Jibun Companion v1.0.6.1」のGitHub Releases配布とWinGet Schema 1.28.0設計"
tags: Flutter,Windows,WinGet,個人開発
published: false
---

Flutter で作成した Windows 向けアプリを一般ユーザーへ届けるとき、「ビルド手順を案内する」だけではほとんど使われません。ハッシュ値が確定した配布物（ZIP・MSIX）と、導入手順が明確なガイドページが揃って初めてインストールへ進みます。

**`v1.0.6.1`（`windows-companion-1.0.6.1`）** では、不変タグ付きの GitHub Releases 配布物と、WinGet Schema `1.28.0` 準拠のマニフェスト一式を整理して公開しました。

配布アーカイブ一覧：
https://github.com/kanta13jp1/my_web_app/releases/tag/windows-companion-1.0.6.1

## 不変タグURLと依存パッケージの明示

`*-latest` のような可変タグは人間には便利でも、後からファイルが差し替わるためパッケージマネージャーの検証に不向きです。そこでバージョン固定の設計へ切り替えました。

- **不変タグ `windows-companion-1.0.6.1`**: `jibun-windows-companion.zip`（`42,105,283 bytes`）と `.msix`・`.cer` を固定 URL として公開し、ダウンロード後の検証を再現可能にしました。
- **ランタイム依存の宣言**: WinGet マニフェスト（Schema `1.28.0`）へ `Microsoft.VCRedist.2015+.x64` 依存を明記し、`winget validate` を通過させた状態で `microsoft/winget-pkgs#494847` を提出済みです。
- **3段階の安全導入ガイド**: まず ZIP の中身を確認し、必要に応じてユーザー領域限定の証明書確認を経て、オフライン環境でも日常データやストレージ整理を進められる導線を公式ブログ（`5d7928f6`）として公開しています。

## 今後の配布検証

現在は GitHub Releases からの直接ダウンロードと、WinGet 審査・ストア登録準備を並行しています。Windows 個人開発アプリの配布形式として、ZIP・MSIX・WinGet のどれが最も導入しやすいと感じるか、ぜひフィードバックをお寄せください。
