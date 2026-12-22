# メールのリンクを別のブラウザでも使えるようにする (token_hash)

## なぜ

Magic Link と登録確認メールは、いまは PKCE の `?code=` で戻ってくる。
code verifier はリンクを送ったブラウザの localStorage にしか無いため、
iPhone のメールアプリ内ブラウザなど別のブラウザで開くとログインできない
(MY-WEB-APP-D, 2026-12-19)。1.0.2753 (#7120) からは案内と再送ボタンを出しているが、
ログインまでは進めない。

`{{ .TokenHash }}` を直接アプリに渡し、アプリが `verifyOTP(token_hash)` を呼べば、
verifier が要らないのでどのブラウザでもログインできる。

## リンクの形

```
{{ if .RedirectTo }}{{ .RedirectTo }}{{ else }}{{ .SiteURL }}{{ end }}#token_hash={{ .TokenHash }}&type=email
```

- `#` の後ろに付ける。ショップの戻り先は `/login?shop_product=...&utm_...` と
  すでに `?` を持つので、`?token_hash=` を足すと URL が壊れる。Supabase の例にある
  `&next={{ .RedirectTo }}` もエスケープされないため同じく壊れる。
- アプリは `usePathUrlStrategy()` なので `#` 以降は画面の行き先に使っていない。
- `#` 以降はサーバーに送られないので、トークンが Hosting のログや Referer に残らない。
- `RedirectTo` が空のとき (許可リスト外など) は Site URL に戻す。
- `type=email` は Magic Link と登録確認の両方で使える (`signup` / `magiclink` は旧名)。

アプリ側 (`lib/services/auth_callback_url.dart`) は `#` と `?` の両方を読み、
描画前に `verifyOTP` を呼んで、`token_hash` と `type` だけをアドレスバーから外す
(`shop_product` などは残すので、ショップの商品ページへの戻りはそのまま動く)。
失敗は画面の案内 (期限切れ / 通信エラー) と Sentry の warning
`supabase-auth-email-token-hash-failed` に出る。

## 切り替え手順 (Kanta が行う)

1. このアプリの変更を本番にデプロイし、`version.json` で反映を確かめる。
   **テンプレートを先に変えると、古いアプリは `#token_hash` を読めずログインできない。**
2. Supabase ダッシュボード > Authentication > Emails (Templates) で、
   **Magic Link** と **Confirm signup** の 2 つだけ、本文の `{{ .ConfirmationURL }}` を
   上の「リンクの形」に置き換える。文面やほかのテンプレート
   (Reset password / Invite / Change email) はそのまま。
3. 確かめる:
   - PC の Chrome でリンクを送り、iPhone のメールアプリで開いてログインできる。
   - ショップの商品から「ログイン」→ 別のブラウザでリンクを開き、商品ページに戻る。
   - 新規登録の確認メールを別のブラウザで開き、ログインできる。
   - 一度使ったリンクをもう一度開くと「期限切れか、すでに使われています」が出る。
4. Sentry で `supabase-auth-link-opened-in-other-browser` が増えなくなり、
   `supabase-auth-email-token-hash-failed` が期限切れなど少数に収まることを見る。

切り替え前に送ったメールは従来の `/auth/v1/verify` のリンクのままで、引き続き使える。

## 戻し方

テンプレートの該当部分を `{{ .ConfirmationURL }}` に戻すだけ。アプリ側は
`token_hash` が来なければ何もしないので、戻してもそのままでよい。

## 注意

- メールのセキュリティ製品がリンクを先に開いて JavaScript まで実行すると、
  トークンを使われてしまうことがある。これは従来の `/auth/v1/verify` のリンクでも同じ。
- Reset password も別のブラウザでは同じ問題があるが、パスワード変更画面の流れが
  違うため今回は対象外。
