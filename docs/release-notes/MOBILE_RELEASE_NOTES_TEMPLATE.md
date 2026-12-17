# モバイル リリースノート雛形 — iOS / Android 同時リリース

> 使い方: リリースごとにこのファイルをコピーし、`<>` のプレースホルダを埋めて使う。コピー先は GitHub Release (タグ `mobile-v<version>`) または `docs/release-notes/` 配下のリリース別ファイルとする。共通分は両プラットフォームで同一文面を使い、差分がある場合だけプラットフォーム別セクションに分けて書く。
> 判定チェックリスト: [`../MOBILE_SIMULTANEOUS_RELEASE_CHECKLIST.md`](../MOBILE_SIMULTANEOUS_RELEASE_CHECKLIST.md)

---

# 自分株式会社 モバイル <versionName> (build <buildNumber>)

- リリース日: <YYYY-MM-DD>
- 対象コミット: <main の SHA>
- 配布先: Android: Play Internal testing / iOS: TestFlight
- 同時リリース判定: <Go / Conditional Go (片方先行の内訳を §6 に記入)>

## ハイライト (両プラットフォーム共通)

- <ユーザー向けの主な変更を 1 行ずつ。内部実装ではなく、使えるようになったこと / 変わったことを書く>

## 変更点 (両プラットフォーム共通)

### 新機能

- <>

### 改善

- <>

### 修正

- <>

## Android のみ

- <Android 固有の変更・注意点。無ければ「なし」と書く>

## iOS のみ

- <iOS 固有の変更・注意点。無ければ「なし」と書く>

## 既知の問題

- <両プラットフォーム共通 / Android のみ / iOS のみ を区別して書く。無ければ「なし」と書く>

## 検証サマリー

| 項目 | Android | iOS |
| --- | --- | --- |
| artifact | AAB (release 署名) | IPA / simulator CI artifact |
| metadata gate | pass / fail | pass / fail |
| distribution readiness gate (strict) | pass / fail | pass / fail |
| プロダクトスモーク (起動 / ログイン / 主要画面 / ログアウト) | pass / fail | pass / fail |

## ストア提出用テキスト (必要な場合のみ)

### Android (Play Console: リリースノート欄)

<Play の文字数制限に収まる短文。ハイライトから抜粋する>

### iOS (App Store Connect: What's New / TestFlight テストメモ)

<TestFlight の「テストする内容」にそのまま貼れる短文。テストしてほしい観点を明記する>

## 関連リンク

- GitHub Release: <URL>
- 同時リリース判定の記録: <Issue / PR の URL>
- 変更 PR 一覧: <URL>
