---
title: "ブログ記事をAIにそのまま渡せるWordPressプラグインを軽量17.9KBで作った話"
tags: WordPress,Markdown,AI,opensource
published: false
---

ブログ記事や技術メモを読んでいて「この手順をまるごとAIに読み込ませて整理したい」と思ったとき、ブラウザ上で本文だけを選択コピーすると、サイドバーや目次、日付バッジまで混ざって整形の手間が増えがちです。

そこで、記事ページから余計な装飾を除いたきれいなMarkdownを1クリックでコピー・保存できる軽量WordPressプラグイン「[copy-markdown-for-ai](https://github.com/kanta13jp1/copy-markdown-for-ai)」を公開しました。

## 何ができるようになるか

1. **本文だけをMarkdownで即コピー**
   記事のそばに表示される操作バーから、見出しやコードブロック・リンクを保ったままクリップボードへコピーできます。
2. **`.md`ファイルとして直接ダウンロード**
   AIツールへファイルを添付したい場面では、記事ごとのMarkdownファイルをそのまま保存できます（テスト投稿 `hello-world.md` で実測 `179 bytes`）。
3. **配布ZIP 17.9KBの軽さ**
   開発用の `src` や `node_modules`、ストア用画像アセットを配布物から切り離し、最終ZIPサイズは `17,922 B`（18ファイル）に収めました。

## 公開前の実機・自動チェック結果

WordPress Playground 上の実画面検証（`HTTP 200`）で、4ボタン描画・コピー完了表示（`Copied Markdown to clipboard.`）・Markdownファイル出力・コンソールエラー `0` 件を確認しています。また GitHub Actions（`php-lint` / `build-and-lint` / `plugin-check`）も全 3 ジョブ通過済みです。

ソースコードは GitHub で公開しています：
https://github.com/kanta13jp1/copy-markdown-for-ai

皆さんは技術ブログや手順書をAIに読ませるとき、コピーボタンと `.md` ダウンロードのどちらをよく使いますか？
