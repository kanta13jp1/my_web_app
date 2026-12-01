# ブログのシェアカード

公開記事URLに記事固有のタイトル・概要・画像を初期HTMLで返します。本文やログイン後の操作は従来のFlutterアプリが描画します。

Cloud Runサービス blog-share-cards（asia-northeast1）をFirebase Hostingの /blog/post と /blog/share-image.png に接続します。サービスは既存の匿名公開記事APIとFlutterの /index.html を読みます。公開済み記事の本文に自社の公開画像がある場合はそれを優先し、画像がなければタイトル入りの1200×630のPNGを生成します。

## 地方議員データベースの共有

Firebase Hosting の `/local-election-700` と `/local-election` は、同じ選挙ページ専用メタデータを返します。正規URLは `/local-election-700` です。別名へのアクセスもHTTP 200で応答し、ブラウザーではFlutterの起動前にURLを正規パスにそろえます。クエリとフラグメントは引き継ぎます。カード画像は `/election/share-image.png` でPillowが生成する1200×630のPNGです。本文は従来どおりFlutterが描画します。

Cloud Runを先にデプロイし、Firebase Hostingを更新します。選挙ページの2パスと画像パスは、Hostingのデプロイ時に最新のCloud Runリビジョンへ固定されます。

## 検証

bash services/blog-share-cards/build-image.sh blog-share-cards で作ったイメージで python -B -m unittest test_server.py を実行します。公開後は2記事の生のHTMLから og:image と twitter:image を読み、画像の内容が異なることを照合します。アプリの起動、欠番の404、公開記事API障害時のFlutterシェル応答も検証します。

選挙ページは両URLの生HTMLでタイトル、正規URL、カード画像、Flutterの起動スクリプトを確認します。画像URLが1200×630のPNGを返し、ルートページと異なることも照合します。通常ブラウザーでページを開き、選挙ページが描画されることを確認します。Xの既存投稿はカードがキャッシュされる場合があります。新規投稿の作成画面でもプレビューを確認します。
