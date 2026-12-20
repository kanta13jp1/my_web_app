import 'package:flutter/material.dart';

class UserManualPage extends StatelessWidget {
  const UserManualPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF1E293B);
    final subColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final accentColor =
        isDark ? const Color(0xFF818CF8) : const Color(0xFF3949AB);

    return Scaffold(
      appBar: AppBar(title: const Text('自分株式会社 ユーザーマニュアル'), elevation: 0),
      body: ListView(
        padding: const EdgeInsets.all(24.0),
        children: [
          _buildIntroCard(accentColor),
          const SizedBox(height: 24),
          _buildSectionTitle('1. ホーム画面の使い方', textColor),
          _buildContent(
            'ログイン後に「ホーム画面（経営コックピット）」が表示されます。\n\n'
            '【AppBar（画面右上のアイコン）】\n'
            '・🔔 通知 — 未読バッジ付き。タップで通知一覧へ。\n'
            '・👤 プロフィール設定 — タップするとプロフィール設定画面が開きます。\n'
            '  ※ 表示名・アイコン・自己紹介・SNSリンクなどを設定できます。\n'
            '・☀️/🌙 テーマ切替 — ライト/ダークモードを切り替えます。\n'
            '・⚙️ 設定 — アプリ全体の設定（通知・データ管理など）。\n'
            '・⏻ ログアウト — セッションを終了します。\n\n'
            '【画面上部（スクロール不要）】\n'
            '・「AI大学」バナー（最上部）: 対応プロバイダー数・学習済み数・連続学習日数を確認できます。タップで AI大学へ移動します。\n'
            '・「ギター録音スタジオ」バナー: メイン機能。タップで録音スタジオへ。\n'
            '・「GROWTH ROADMAP」カード: 短期・中期・長期計画と競合21社'
            '（Notion/EverNote/MoneyForward/X/Animaworks/Claude Code/Codex/netkeiba'
            '/OpenClaw/Claude Cowork/Chatwork/Slack/ジョブカン/Amazon/Google/Microsoft/Discord/LINE/Facebook/Liven/GitHub）'
            'への進捗バーをリアルタイム表示。\n'
            '・プロフィール未設定の場合は「プロフィールを完成させましょう」バナーが表示されます。'
            '「設定する」をタップするとプロフィール設定画面へ移動します。\n'
            '・「競合機能比較」カード: 競合21製品との機能対比をタブで確認できます（実装済み✅ / 未実装❌）。\n'
            '・「開発・成長実績」カード: 右上のドロップダウンで「今日・今週・今月・直近3ヶ月」などを選択すると開発実績一覧を表示します。\n'
            '・「今日の名言」カード: 哲学者の名言が毎日更新されます。X へのシェアや画像URLのコピーが可能です。\n\n'
            '【スクロールすると表示されるセクション（主なもの）】\n'
            '・QUICK ACCESS — 全ツールをセクション別に表示\n'
            '  - 今日の運用: モーニングブリーフィング・タスク管理・時間浪費ガードなど\n'
            '  - 特別案件: 緊急案件・重要プロジェクト管理\n'
            '  - 生活・整理: 禁欲ガード・断捨離（デジタル/リアル）\n'
            '  - 財務・健康・人事: 財務管理(CFO)・資産管理・健康管理\n'
            '  - 知識・意思決定: メモ一覧(CKO)・カンバンボード・AI組織OS・テンプレートなど\n'
            '  - 成長・発信: インポート・競合比較・開発実績・ユーザーマニュアルなど\n'
            '・OFFICE KPI SNAPSHOT — CFO(財務)・CMO(成長)・CHO(健康)・CHRO(人事) の指標一覧\n'
            '・開発・成長実績 — 実装済み機能の履歴（期間フィルタあり）\n'
            '・競合機能比較カード — 21競合との機能比較をタブで表示\n'
            '・Edge Functions 実装状況 — バックエンド API の UI 連携状況\n\n'
            '※ QUICK ACCESS セクションのグリッドボタンをタップして各機能を開きます。\n\n'
            '【性格診断バナー】\n'
            '画面上部にあなたの性格タイプが表示されます（MBTI 16タイプ診断済みの場合）。\n'
            'タイプ名・キャッチコピー・メモ術アドバイスをワンタップで確認できます。\n'
            '未診断の場合は「性格診断を受ける」ボタンが表示されます。\n'
            '※ 性格診断: 「QUICK ACCESS」→「知識・意思決定」→「性格診断(MBTI)」からアクセス可。\n\n'
            '【ロックアイコン（🔒）が表示される場合】\n'
            '以下の条件をすべて満たすと、一部の探索的機能のロックが解除されます:\n'
            '1. 「QUICK ACCESS」→「今日の運用」→「モーニングブリーフィング」を当日中に開く\n'
            '2. 未完了の緊急タスク（赤いアラート）がない\n'
            '3. 禁欲ガード逸脱カウントが0\n'
            '新規ユーザーの方は まず「QUICK ACCESS」→「今日の運用」→「モーニングブリーフィング」から始めてください。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('2. ノート・メモの作成と管理', textColor),
          _buildContent(
            '【新規ノート作成】\n'
            'ホーム画面を下にスクロール →「QUICK ACCESS」セクション →「知識・意思決定」タブ →「新規事業起案」ボタンをタップ。\n'
            'エディタが開いたら、タイトルと本文を入力してください。\n\n'
            '【メモ一覧の確認】\n'
            '「QUICK ACCESS」→「知識・意思決定」→「メモ一覧 (CKO)」をタップ。\n\n'
            '【Markdown 対応】\n'
            '# 見出し1 / ## 見出し2 / **太字** / *斜体* / ``` コードブロック ``` が使えます。\n\n'
            '【AI 文章補助】\n'
            'エディタ右上の「AI」ボタンをタップ。文章の要約・改善案・次アクションを自動生成します。\n\n'
            '【バージョン履歴】\n'
            'エディタ右上の「時計」アイコンをタップすると最新30件の保存スナップショットが表示されます。\n'
            'バージョンをタップ →「このバージョンに復元」で以前の内容に戻せます。\n\n'
            '【公開メモへの変換】\n'
            'エディタ右上の「🌐（公開）」アイコンボタンをタップ → 確認ダイアログが表示されます。\n'
            '「公開する」をタップすると公開リンク（例: /public-memo?id=abc12345）が生成されます。\n'
            'X(Twitter)などで共有するとタイトルと要約がカードで表示されます（OGP対応）。\n'
            '※ タイトルを入力した状態でないと公開できません。\n\n'
            '【カンバンボード】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「カンバンボード」をタップ。\n'
            'いつかやるタスクを To Do / 進行中 / 完了 の3列で管理できます。\n'
            'カード右上の「⋮」→「進行中に移動」「完了にする」でステータスを変更します。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('3. 外部アプリからのデータ移行（インポート）', textColor),
          _buildContent(
            '自分株式会社は Notion (CSV/API) / Evernote (ENEX) / Markdown / Excel (XLSX) / Word (DOCX) / Business CSV ファイルからのインポートに対応しています。\n'
            'MoneyForward・X (Twitter)・GitHub は直接インポート未対応のため、下記の手順でファイル形式を変換してからご利用ください。\n\n'
            '【インポート画面の開き方】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「インポート」ボタンをタップ。\n'
            '（または、アドレスバーに /import を入力してアクセス）\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【Notion からのエクスポート手順】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '1. Notion を開き（Web版: notion.so / デスクトップアプリ）、エクスポートしたいページを開く\n'
            '2. ページ右上の「…（その他のオプション）」ボタンをクリック\n'
            '3. 表示されたメニューから「エクスポート」を選択\n'
            '4. エクスポート形式:「Markdown & CSV」を選択し、「サブページを含める」をオン\n'
            '5.「エクスポート」ボタンをクリック → ZIP ファイルがダウンロードされます\n'
            '6. ダウンロードした ZIP を解凍し、中の .csv ファイルを取り出す（インポート画面は .csv 拡張子のみ選択可能なため、ZIP のままでは選択できません）\n'
            '7. 自分株式会社のインポート画面で「ファイルを選択」→取り出した .csv を選択 →「インポート開始」をタップ\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【Evernote からのエクスポート手順】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '1. Evernote デスクトップアプリを開く（Web 版はエクスポート非対応）\n'
            '2. エクスポートしたいノートをすべて選択（Ctrl+A または Cmd+A で全選択）\n'
            '3.「ファイル」メニュー →「ノートをエクスポート」を選択\n'
            '4. 保存形式:「ENEX 形式（.enex）」を選択し「保存」\n'
            '5. 自分株式会社のインポート画面で「ファイルを選択」→ .enex ファイルを選択\n'
            '6.「インポート開始」をタップ → メモ・添付ファイルを自動インポートします\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【MoneyForward からのエクスポート手順】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '※ MoneyForward の日本語ヘッダー（日付・内容・金額 等）は「Notion (CSV)」の列形式と異なり、取り込めない場合があります。Excel 形式に変換し、取り込み前のプレビューで件数と本文を確認してください。\n'
            '1. MoneyForward ME にログイン（moneyforward.com）\n'
            '2. 画面左上のメニューアイコン（≡）→「家計簿」→「明細」タブをタップ\n'
            '3. 画面右上の「エクスポート」ボタン →「CSV ダウンロード」を選択し、期間を指定してダウンロード\n'
            '4. ダウンロードした CSV を Excel（または Google スプレッドシート）で開き、「名前を付けて保存」→ 形式「Excel ブック (.xlsx)」で保存\n'
            '5. 自分株式会社のインポート画面で「Excel (XLSX)」を選び「ファイルを選択」→保存した .xlsx を選択\n'
            '6.「インポート開始」をタップ →「内容」列の値を本文としてノートを行ごとに取り込みます。金額・日付を会計データとして復元する機能ではありません。\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【X (Twitter) からのデータ移行】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '※ X の公式アーカイブは ZIP 内の JavaScript ファイル形式のため、インポート画面では直接読み込めません（.zip 拡張子は選択できません）。\n'
            '1. X「設定とサポート」→「設定」→「アカウント」→「データのアーカイブをダウンロード」から ZIP を取得\n'
            '2. 残したいツイートの本文をテキストエディタにコピーし、.md または .txt ファイルとして保存\n'
            '3. 自分株式会社のインポート画面で「Markdown」を選び、保存したファイルを選択 →「インポート開始」\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【GitHub からのデータ移行】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '※ GitHub のアカウントデータエクスポートは .tar.gz 形式のため、インポート画面では直接読み込めません（対応拡張子外）。\n'
            '1. GitHub「Settings」→「Archives」→「Export account data」から .tar.gz を取得、または残したい README・Issue 本文をコピー\n'
            '2. 取り込みたい内容を .md ファイルとして保存（1 リポジトリ・1 Issue = 1 ファイル推奨）\n'
            '3. 自分株式会社のインポート画面で「Markdown」を選び、保存したファイルを選択 →「インポート開始」\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【LINE Keep / LINEメモからのデータ移行】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '1. LINEアプリ →「Keep」または「メモ」を開く\n'
            '2. メモのテキストをコピー（長押し → コピー）\n'
            '3. 自分株式会社のメモエディタに貼り付けて保存\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【Google Keep / Docs からのデータ移行】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '1. Google Keep: keep.google.com を開く →「その他のオプション（⋮）」→「コピー」または本文をコピー\n'
            '2. Google Docs: ドキュメントを開き →「ファイル」→「ダウンロード」→「Markdown (.md)」を選択\n'
            '3. 自分株式会社のインポート画面で .md ファイルを選択 →「インポート開始」\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【Microsoft OneNote からのデータ移行】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '1. OneNote デスクトップアプリを開く\n'
            '2. エクスポートしたいページを右クリック →「ページのエクスポート」→「Word (.docx)」\n'
            '3. 保存したファイルのテキストをコピーして自分株式会社のメモエディタに貼り付け\n\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '【Markdown ファイルの直接インポート】\n'
            '━━━━━━━━━━━━━━━━━━━\n'
            '1. .md ファイルまたは .txt ファイルを用意\n'
            '2. インポート画面で「ファイルを選択」→ファイルを選択\n'
            '3.「インポート開始」をタップ\n\n'
            '※ インポート後は「QUICK ACCESS」→「知識・意思決定」→「メモ一覧」でデータを確認できます。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('4. 独自機能・機能差の一覧（比較条件の明記）', textColor),
          _buildContent(
            '※ この一覧は公開情報に基づく機能有無（実装済み✅ / 未実装❌）の整理であり、'
            '他社専用アプリに対する顧客成果の優位性を実証したものではありません。'
            '標本数・観察期間・比較条件を備えた実ユーザー比較成果は未検証です。\n\n'
            '【AI エグゼクティブ組織 (AI組織OS)】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「AI組織OS」をタップ。\n'
            'CEO/CFO/CMO/CHROなどのAIペルソナが多角的にアドバイスします。\n\n'
            '【記憶ドリル（スペーシング反復）】\n'
            'ホーム画面「QUICK ACCESS」→「今日の運用」→「暗記ドリル (日課)」をタップ。\n'
            '忘却曲線に基づいた最適タイミングで復習を促します。\n'
            'メモエディタの「記憶ドリルに追加」ボタンで教材を登録できます。\n\n'
            '【財務管理・資産管理 (CFO)】\n'
            'ホーム画面「OFFICE KPI SNAPSHOT」の CFO 欄「→」ボタン、または「QUICK ACCESS」→「財務・健康・人事」→「財務管理 (CFO)」をタップ。\n'
            '収入・支出・資産を記録すると資産グラフに自動反映されます。\n\n'
            '【禁欲ガード】\n'
            'ホーム画面「QUICK ACCESS」→「生活・整理」→「禁欲ガード」をタップ。\n'
            '「浪費耐性トレーニング」で「買わずに耐えた / 開かずに戻った / 不便を受け入れた」を記録できます。\n'
            '我慢回数・防いだ出費・取り戻した時間・連続日数が積み上がり、浪費を断る精神性を育てます。\n\n'
            '【断捨離ツール】\n'
            'ホーム画面「QUICK ACCESS」→「生活・整理」→「断捨離 (デジタル)」または「断捨離 (リアル)」をタップ。\n\n'
            '【行動・発言レビュー】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「行動・発言レビュー」をタップ。\n\n'
            '【思考アンカー】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「思考アンカー」をタップ。\n\n'
            '【今日の名言・SNSシェア】\n'
            'ホーム画面上部の「今日の名言」カード → X でシェア / リンクコピーボタンをタップ。\n'
            '哲学者の名言を毎日1件表示し、画像付きでSNSにシェアできます。\n\n'
            '【カンバンボード】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「カンバンボード」をタップ。\n'
            'タスクを To Do / 進行中 / 完了 の3列で管理します（Notion ボードビュー相当）。\n'
            '上部のテキストフィールドで新規タスクを追加できます。\n\n'
            '【テンプレートマーケットプレイス】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「テンプレート」をタップ。\n'
            '17種類のメモテンプレートをワンタップで適用できます。\n\n'
            '【友達招待（リファラル）】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「友達招待」をタップ。\n'
            '紹介リンクをコピーして友達に送ると招待実績が記録されます。\n\n'
            '【データベース (Notion Database相当)】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「データベース」をタップ。\n'
            '自由なカラム構成でデータを表形式管理できます（Notion のデータベースビュー相当）。\n'
            '1.「+ テーブルを作成」でテーブル名を入力して作成\n'
            '2. 左上の「+ カラム」でカラムを追加（テキスト/数値/日付/チェックボックス/セレクト）\n'
            '3.「+ 行を追加」で行を挿入し、セルをタップしてインライン編集\n'
            '4. カラム名の「✏️」でカラム削除、行末の「🗑️」で行削除が可能です。\n\n'
            '【Build in Public X シェア】\n'
            'ホーム画面上部の「Build in Public でシェア」カードをタップ。\n'
            '使用日数・連続ログイン日数・メモ数が自動集計され、X(Twitter)に投稿できます。\n'
            '「X (Twitter) でシェア」ボタンをタップすると統計入り投稿文が自動生成されます。\n\n'
            '【仮想秘書へのタスク依頼】\n'
            '※ 初回利用前に「AI組織OS」を一度開いて20人の仮想エージェントを初期化してください。\n'
            'ホーム画面上部の「仮想秘書にタスクを依頼」カードに自然言語でタスクを入力。\n'
            '例: 「来週のブログを準備する」「広告費の見直し」「新規事業の企画を考える」\n'
            'キーワードを自動解析して最適な担当部署（CFO室・CMO室・開発部・広報部など）に振り分け、\n'
            'AI 組織 OS のタスクとして登録します。\n'
            '1. AI組織OS（ホーム→「QUICK ACCESS」→「知識・意思決定」→「AI組織OS」）を一度開く（初回のみ）\n'
            '2. ホーム画面に戻りテキストフィールドにタスク内容を入力\n'
            '3. 送信ボタン（紙飛行機アイコン）をタップ、またはキーボードの送信キーを押す\n'
            '4.「→ [担当エージェント名] ([部署名]) に委任しました」と表示されれば完了\n'
            '5. AI 組織 OS で担当部署のタスクを確認できます。\n\n'
            '【AI ゴール分解（12部署へ配布）】\n'
            'ホーム画面を下にスクロールし「開発・成長実績」カードの直下の「AI ゴール分解 (12部署へ配布)」カードをタップ。\n'
            '1. ゴールを入力（例: 「ユーザー数を100人にする」「技術ブログを毎日投稿する」）\n'
            '2.「12部署のサブタスクをプレビュー」ボタンをタップ\n'
            '   → CEO室・企画部・開発部・CMO室・広報部・営業部・CS部・CFO室・CHRO室・CHO室・法務部・調達部の\n'
            '     それぞれに対してゴールに沿ったサブタスクが自動生成されます\n'
            '3. 内容を確認後「12部署にタスクを配布する」ボタンをタップ\n'
            '4.「12部署にタスクを配布しました！」と表示されれば完了\n'
            '5. AI 組織 OS で各部署のタスク欄に配布されたタスクが確認できます。\n\n'
            '【緊急取締役会 (AI役員会議)】\n'
            'ホーム画面「QUICK ACCESS」→「特別案件」→「緊急取締役会」をタップ。\n'
            'AI役員（CEO/CFO/CMO/CHRO/CHO）が即席の経営判断・PDCA提案を行います。\n\n'
            '【健康ログ】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「健康ログ」をタップ。\n'
            '体調・睡眠時間・運動記録を日別に入力して健康トレンドを追います。\n\n'
            '【メンタルチェック】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「メンタルチェック」をタップ。\n'
            'ストレスレベル(1–5)と気分メモを記録。グラフで週次推移を確認できます。\n\n'
            '【医療メモ】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「医療メモ」をタップ。\n'
            '服薬・通院・症状を記録し、次回受診時の準備に活用します。\n\n'
            '【財務レポート】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「財務レポート」をタップ。\n'
            '月次収支・予算達成率・資産推移をグラフで一覧確認できます。\n\n'
            '【設定】\n'
            'ホーム画面「QUICK ACCESS」→「生活・整理」→「設定」をタップ、または\n'
            'ホーム画面右上の歯車アイコン（⚙）をタップしても開けます。\n'
            'テーマ切替・プロフィール・資産管理・フィードバック送信へのナビゲーションハブです。\n\n'
            '【実績・リワード】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「実績・リワード」をタップ。\n'
            '実データのポイント・レベル・獲得バッジを確認できます。\n\n'
            '【集中タイマー (Forest競合)】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「集中タイマー」をタップ。\n'
            'ポモドーロ式タイマー（5/15/25/50分プリセット）でセッションを記録します。\n'
            '完了セッション数・集中合計時間・連続日数・集中スコアを週次統計で確認できます。\n\n'
            '【AI文章・要約アシスタント】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「AI文章・要約アシスタント」をタップ。\n'
            '下部タブで「文章作成・改善」と「AI要約・履歴」を切り替えます。\n'
            '文章作成・改善では8種類のAI支援から選びます:\n'
            '① 文章改善: 読みやすく自然な日本語に校正\n'
            '② 続きを書く: 文章の続きを自動生成\n'
            '③ 翻訳: 英語・中国語・韓国語など多言語に翻訳\n'
            '④ トーン変換: フォーマル/カジュアル/SNS向けなど5トーン\n'
            '⑤ タイトル提案 ⑥ 議事録生成 ⑦ Xスレッド ⑧ ブログ記事\n'
            'AI要約・履歴では長文を要約し、過去の要約も確認できます。\n'
            '文章作成結果はコピーボタンでクリップボードにコピーできます。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('5. 公開メモと共有', textColor),
          _buildContent(
            '【公開メモの作成】\n'
            '1. 「QUICK ACCESS」→「知識・意思決定」→「新規事業起案」をタップしてエディタを開く\n'
            '2. タイトルと本文を入力して保存する\n'
            '3. エディタ右上の「🌐（公開）」アイコンをタップ → 確認ダイアログで「公開する」をタップ\n'
            '4. 「/public-memos で確認できます」というメッセージが表示されれば公開完了です\n\n'
            '【公開メモの一覧】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「公開メモ一覧」をタップ。\n'
            'またはアドレスバーに /public-memos を入力。\n\n'
            '【SNS シェア時の表示】\n'
            '公開リンクを X(Twitter) などで共有すると、メモのタイトルと要約がカードで表示されます（OGP対応）。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('6. 成長ロードマップ・開発実績の確認', textColor),
          _buildContent(
            '【GROWTH ROADMAP カード（ホーム画面上部）】\n'
            '短期・中期・長期計画と競合21社に対する登録者数の進捗をリアルタイム確認できます。\n\n'
            '【開発・成長実績カード】\n'
            'ホーム画面上部の「開発・成長実績」カード右上のドロップダウンで期間を選択（今日・今週・今月・直近3ヶ月など）。\n'
            '「＋」ボタンから新しい実績を手動追加することもできます。\n\n'
            '【成長ミッション（KPI ダッシュボード）】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「成長ミッション」をタップ。\n'
            'KPI・獲得チャネル・週次ダイジェストを確認できます。\n\n'
            '【競合機能比較カード】\n'
            'ホーム画面「競合機能比較」カードをタップするとタブが展開します。\n'
            '競合21社（Notion〜GitHub）の公開機能一覧と本サービスの実装有無を比較確認できます'
            '（機能差の整理であり、顧客成果の比較検証ではありません）。\n\n'
            '【競合比較ページ（SEO対応）】\n'
            'アドレスバーに /vs-notion, /vs-line, /vs-cursor, /vs-shopify など1894社分の比較ページが用意されています。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('7. AI・モーニングブリーフィング', textColor),
          _buildContent(
            '【モーニングブリーフィング】\n'
            'ホーム画面「QUICK ACCESS」→「今日の運用」→「モーニングブリーフィング」をタップ。\n'
            '今日の優先事項・天気・スケジュールを AI がまとめて提示します。\n\n'
            '【緊急取締役会】\n'
            'ホーム画面「QUICK ACCESS」→「特別案件」→「緊急取締役会」をタップ。\n'
            'AI 役員（CEO/CFO/CMO/CHRO/CHO）が即席の経営判断・PDCA提案を行います。\n\n'
            '【AI大学】\n'
            'ホーム画面最上部の「AI大学」バナー、または「QUICK ACCESS」→「知識・意思決定」→「AI大学」をタップ。\n'
            '複数の AI プロバイダーを横断して学び、クイズ・ランキング・学習記録を確認できます。\n\n'
            '【思考停止ログ (今日の運用)】\n'
            'ホーム画面「QUICK ACCESS」→「今日の運用」→「思考停止ログ」をタップ。\n'
            '必須タスクと読書ループを処理して思考リソースを節約します。\n\n'
            '【週末ストック / 思考ネタ (今日の運用)】\n'
            'ホーム画面「QUICK ACCESS」→「今日の運用」→「週末ストック / 思考ネタ」をタップ。\n'
            '土曜の積み残しとアイデアを整頓します。\n\n'
            '【市場分析 (CMO)】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「市場分析 (CMO)」をタップ。\n'
            '市場・競合・集客指標を俯瞰して成長戦略を立案します。\n\n'
            '【マインドマップ】\n'
            'ホーム画面「QUICK ACCESS」→「知識・意思決定」→「マインドマップ」をタップ。\n'
            '思考構造を視覚的に整理します。ノードを追加・削除して自由に構造化できます。\n\n'
            '【健康管理 (CHO)】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「健康管理 (CHO)」をタップ。\n'
            '健康指標と習慣を一元管理します。\n\n'
            '【人事厚生 (CHRO)】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「人事厚生 (CHRO)」をタップ。\n'
            '福利厚生や生活支援を管理します。\n\n'
            '【資産管理】\n'
            'ホーム画面「QUICK ACCESS」→「財務・健康・人事」→「資産管理」をタップ。\n'
            '投資・貯蓄・資産ポートフォリオを一元管理します。\n\n'
            '【ワードローブ整理】\n'
            'ホーム画面「QUICK ACCESS」→「生活・整理」→「ワードローブ整理」をタップ。\n'
            '服の棚卸しと状態確認を行います。\n\n'
            '【断捨離 (リアル)】\n'
            'ホーム画面「QUICK ACCESS」→「生活・整理」→「断捨離 (リアル)」をタップ。\n'
            '現実の持ち物を写真付きで整理します。\n\n'
            '【AI稼働モニター】\n'
            'ホーム画面「QUICK ACCESS」→「生活・整理」→「AI稼働モニター」をタップ。\n'
            'AI モデルの状態や疎通を確認します。\n\n'
            '【プレスリリース生成 (CMO)】\n'
            'ホーム画面「QUICK ACCESS」→「成長・発信」→「プレスリリース生成 (CMO)」をタップ。\n'
            'SNS・Zenn・note 向けの広報文を AI が生成します。\n\n'
            '【2026衆院選 勝利戦略室】\n'
            'ホーム画面「QUICK ACCESS」→「特別案件」→「2026 衆院選 勝利戦略室」をタップ。\n'
            'AI参謀と地域特性を踏まえた選挙戦略を立案します。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('8. プロフィール設定', textColor),
          _buildContent(
            '【プロフィール設定画面の開き方】\n'
            '・ホーム画面上部の「プロフィールを完成させましょう」バナー →「設定する」をタップ\n'
            '・または、アドレスバーに /profile-settings を直接入力してアクセス\n\n'
            '【設定できる項目】\n'
            '・表示名（リーダーボードに表示される名前）\n'
            '・生年月日（死生観クロックの残り時間計算に使用）\n'
            '・目標寿命（デフォルト 80 歳）\n'
            '・自己紹介（200文字以内）\n'
            '・ウェブサイト URL\n'
            '・場所\n'
            '・Twitter ハンドル (@username 形式)\n'
            '・GitHub ハンドル\n'
            '・プロフィール画像（PNG/JPG/WebP/GIF、5MB以下）\n'
            '・プロフィール公開設定（他ユーザーからの表示 ON/OFF）\n\n'
            '【保存方法】\n'
            '右上の 💾 アイコンをタップ、または画面下部の「プロフィールを保存」ボタンをタップ。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('9. 技術ブログ投稿管理', textColor),
          _buildContent(
            '毎日の技術ブログ投稿をこのアプリで管理できます。\n\n'
            '【投稿管理画面の開き方】\n'
            '・ホーム画面「QUICK ACCESS」→「成長・発信」→「ブログ投稿管理」をタップ\n'
            '・または、アドレスバーに /tech-blog-tracker を入力\n\n'
            '【対応プラットフォーム（11種類）】\n'
            'Zenn / Qiita / はてなブログ / note / Medium / dev.to / Hashnode / Substack / GitHub Pages / NOTION / X Article\n\n'
            '【使い方】\n'
            '1. 今日投稿したプラットフォームを選択\n'
            '2.「記録する」ボタンをタップ\n'
            '3. 連続投稿ストリーク数と過去30日の投稿履歴が表示されます\n'
            '4. 未投稿の日はリマインダーとして未投稿バッジが表示されます\n\n'
            '【Claude Code Schedule による自動化】\n'
            'blog-draft タスク（毎朝08:00 JST実行）が直近のコミット内容を元に\n'
            'ブログ下書きを docs/blog-drafts/ に自動生成し、blog_posts テーブルに記録します。\n'
            '管理者ダッシュボード（要: 管理者権限）の「ブログ投稿管理」カードから\n'
            'draft → posted へのステータス更新・投稿URLの記録が可能です。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('10. ゲーミフィケーション・チャレンジ・報酬', textColor),
          _buildContent(
            '【ログインストリーク】\n'
            'ホーム画面上部に「連続ログイン日数」カードが表示されます。\n'
            '毎日アクセスすると連続日数が増え、3日・7日・30日・100日・365日でバッジが変わります（✨→⚡→🔥→🏆→👑）。\n\n'
            '【デイリーチャレンジ】\n'
            'ホーム画面の「デイリーチャレンジ」カードで今日のタスクを確認できます。\n'
            '1. チャレンジが未生成の場合は「チャレンジを生成する」ボタンをタップ\n'
            '2. 各チャレンジのプログレスバーで進捗を確認\n'
            '3. 完了したチャレンジの「受け取る」ボタンをタップしてポイントを獲得\n\n'
            '【報酬・実績バッジ】\n'
            'ホーム画面のデイリーチャレンジカード直下の「報酬・実績バッジを確認する」をタップ。\n'
            'または、アドレスバーに /rewards を入力してアクセス。\n'
            '獲得ポイント・レベル・実績バッジを確認できます。\n\n'
            '【アクティビティフィード】\n'
            'ホーム画面「開発・成長実績」カード直下の「アクティビティフィード」をタップ。\n'
            'または、アドレスバーに /activity-feed を入力。\n'
            '自分の行動履歴・他ユーザーの公開アクティビティを確認できます。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('11. 機能リクエスト', textColor),
          _buildContent(
            '欲しい機能をリクエストできます。他のユーザーの投票数が多いものから優先的に実装されます。\n\n'
            '【機能リクエスト画面の開き方】\n'
            '・アドレスバーに /feature-requests を入力\n\n'
            '【使い方】\n'
            '1.「新しいリクエストを追加」フォームにタイトルと詳細を入力\n'
            '2.「送信」をタップ\n'
            '3. 既存のリクエストに👍投票して優先度を上げることができます\n'
            '4. ステータスが「対応中」「実装完了」に変わるとメールで通知が届きます（メールアドレス入力時）',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('12. 友達招待（リファラル）', textColor),
          _buildContent(
            '友達を招待して一緒に使いましょう。\n\n'
            '【招待リンクのコピー方法】\n'
            'ホーム画面上部の「友達を招待する」カード →「リンクコピー」ボタンをタップ。\n'
            '紹介コード付きURLがクリップボードにコピーされます。\n'
            'X(Twitter)・LINE・Slack などでシェアしてください。\n\n'
            '【管理者向け: スケジュールタスク監視】\n'
            'Claude Code Schedule の実行状況は管理者ダッシュボードの\n'
            '「スケジュールタスク監視」カードで確認できます（要: 管理者権限）。\n\n'
            '【管理者ダッシュボードへのアクセス】\n'
            '・アドレスバーに /admin を直接入力（最速）\n'
            '・ホーム画面「QUICK ACCESS」→「成長・発信」→「管理者ダッシュボード」\n'
            '・ホーム画面「OFFICE KPI SNAPSHOT」→「分析を見る」をタップ',
            subColor,
          ),
          _buildSectionTitle('13. Edge Functions 実装状況', textColor),
          _buildContent(
            'ホーム画面最下部の「Edge Functions 実装状況」カードで、バックエンド API の UI 連携状況を確認できます。\n\n'
            '【見方】\n'
            '・ヘッダー右の進捗バー: 全 Edge Functions のうち UI 実装済みの割合（%）\n'
            '・カードをタップすると展開:\n'
            '  - 🟠 UI 未実装/未連携: 今後 cs-check Schedule が自動実装します\n'
            '  - ✅ UI 実装済み + 操作手順: どのページから呼び出せるかを表示\n'
            '・「Edge Functions 詳細・テストページ」ボタン → 各 Function を手動テスト可能\n\n'
            '【自動化】\n'
            'cs-check Schedule タスク（毎時実行）が UI 未連携の Function を検出し、\n'
            '自動でページ・ルート・ホームのナビゲーションボタンを追加してコミット・プッシュします。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('14. プロフィール完成度', textColor),
          _buildContent(
            '「成長・支援ダッシュボード」の「プロフィール完成度」カードで、自分のプロフィールの埋まり具合を確認できます。\n'
            '（ホーム画面「QUICK ACCESS」→「成長・発信」→「成長・支援ダッシュボード」からアクセス）\n\n'
            '【完成度の計算対象（7項目）】\n'
            '表示名 / アイコン画像 / 自己紹介 / 場所 / Twitter / GitHub / Web サイト URL\n\n'
            '【色の意味】\n'
            '・青（0〜49%）: 基本情報を入力しましょう\n'
            '・黄（50〜74%）: もう少し！\n'
            '・緑（75〜100%）: プロフィールが充実しています\n\n'
            '【100% 達成後】\n'
            '「プロフィール完成」バッジに切り替わります。\n\n'
            '【注意】一部の機能（暗記ドリル・断捨離・AI 組織 OS など）は「ロック」されており、\n'
            'ホーム画面の必須導線（プロフィール設定・メモ作成など）を完了すると開放されます。\n'
            'ロックされた機能は「先に必須導線を完了してください」と表示されます。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('15. 成長・支援ダッシュボード', textColor),
          _buildContent(
            'ホーム画面から退避した補助カードをまとめて確認できるダッシュボードです。\n'
            '（ホーム画面「QUICK ACCESS」→「成長・発信」→「成長・支援ダッシュボード」、または業務メニューからアクセス）\n\n'
            '【AI アシスト】\n'
            '・ノート検索 / クイックタスク入力 / AI ゴール分解 / プロフィール完成度\n\n'
            '【成長シグナル】\n'
            '・成長トレンドグラフ / 競合機能比較 / 紹介シェア / Build in Public シェア\n'
            '・開発実績一覧 / ブログ投稿サマリー / Edge Functions 実装状況\n\n'
            '【継続とモチベーション】\n'
            '・活動カレンダー / 習慣サマリー / リーダーボード / 今日のモチベーション / デイリーチャレンジ\n\n'
            '各カードをタップして詳細機能へ移動できます。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('16. Claude Code Schedule 自動タスク一覧', textColor),
          _buildContent(
            '以下のタスクが定期的に自動実行されています（管理者ダッシュボードで実行状況を確認可能）。\n\n'
            '【毎時実行: cs-check】\n'
            '・CS チケット対応（FAQ 返信 / バグ修正 / エスカレーション）\n'
            '・Edge Function UI 自動連携（UI 未実装の Function に自動でページ追加）\n'
            '・GitHub PR コードレビュー\n'
            '・コード品質問題を GitHub Issue として自動登録\n'
            '・self-heal: flutter analyze エラーを自動修正\n\n'
            '【毎日 08:00 JST 実行: blog-draft】\n'
            '・直近のコミット内容から技術ブログ下書きを自動生成\n'
            '・Zenn / Qiita / note / はてなブログ / Medium / dev.to / Hashnode / Substack / GitHub Pages / NOTION / X Article の 11 プラットフォーム向けにフォーマット変換\n'
            '・投稿管理テーブル（blog_posts）に記録\n\n'
            '【毎日 09:00 JST 実行: daily-report】\n'
            '・日次メトリクス取得・レポート生成\n'
            '・X (@kanta13jp1) への自動投稿\n'
            '・GitHub Issue の自動修復（claude-code-review / bug ラベル付き）\n'
            '・Schedule タスクの実行状況を schedule_task_runs テーブルに記録\n\n'
            '【毎週月曜 09:00 JST 実行: weekly-sns-draft】\n'
            '・週次 SNS 投稿ドラフト生成\n'
            '・依存パッケージの脆弱性チェック\n\n'
            '【管理者ダッシュボードでの確認方法】\n'
            'ホーム → QUICK ACCESS」→「成長・発信 →「管理者ダッシュボード」をタップ\n'
            '→「Schedule タスク実行状況」カードで最終実行日時・ステータスを確認できます。',
            subColor,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('よくある質問（FAQ）', textColor),
          _buildContent(
            'Q1. 登録不要・無料で試せますか？\n'
            'A. はい。トップページから登録やカード情報なしで、AIによるタスク整理を1件試せます。'
            '主要機能は無料で始められます。\n\n'
            'Q2. 有料プランの料金と解約方法を教えてください。\n'
            'A. Pro（月額980円）・Team（1席あたり月額2,980円）の月額プランに加え、'
            '1回限りの100円応援があります。内容・料金は「プランと応援」（/pricing・/billing）画面で確認でき、'
            'Stripe の契約管理画面からいつでも解約できます。\n\n'
            'Q3. 外部データのインポートに対応していますか？\n'
            'A. CSV・Excel（XLSX）・Word（DOCX）・Markdown（.md）・テキスト（.txt）に対応しています。'
            'ZIP 圧縮ファイルは解凍してから該当ファイルを選択してください。\n\n'
            'Q4. 特定商取引法に基づく表記・規約・お問い合わせ先はどこですか？\n'
            'A. 特定商取引法に基づく表記は /tokusho（または /tokushoho）、利用規約は /terms、'
            'プライバシーポリシーは /privacy から確認できます。不具合やご要望はアプリ内のサポート窓口または '
            'GitHub Issues からご連絡ください。',
            subColor,
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('user_manual_open_feedback_button'),
              onPressed: () => Navigator.of(context).pushNamed('/feedback'),
              icon: const Icon(Icons.feedback_outlined, size: 18),
              label: const Text('ご意見・お問い合わせフォームを開く'),
            ),
          ),
          const SizedBox(height: 32),
          Center(
            child: Column(
              children: [
                Icon(Icons.info_outline, size: 18, color: subColor),
                const SizedBox(height: 6),
                Text(
                  'マニュアルは機能追加・UI変更に合わせて随時更新されます。\n最終更新: 2026-03-28 (session34)',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: subColor, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildIntroCard(Color accentColor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accentColor.withAlpha(30), accentColor.withAlpha(10)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, color: accentColor, size: 20),
              const SizedBox(width: 8),
              Text(
                '自分株式会社へようこそ',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: accentColor,
                  height: 1.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'メモ・タスク・資産・習慣をすべて一元管理し、AIの力で自己実現をサポートする統合プラットフォームです。'
            '主要機能は無料で始められます。一部の高度な機能と利用枠にはPro・Teamなどの有料プランがあります。'
            '料金・対象機能・解約条件は「プランと応援」画面で確認してください。',
            style: TextStyle(fontSize: 13, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12.0),
      padding: const EdgeInsets.only(bottom: 4.0),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: color,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _buildContent(String content, Color color) {
    return Padding(
      padding: const EdgeInsets.only(left: 8.0),
      child: Text(
        content,
        style: TextStyle(fontSize: 14, height: 1.8, color: color),
      ),
    );
  }
}
