# ブログのシェアカード

公開記事URLに記事固有のタイトル・概要・画像を初期HTMLで返します。本文やログイン後の操作は従来のFlutterアプリが描画します。

Cloud Runサービス blog-share-cards（asia-northeast1）をFirebase Hostingの /blog/post と /blog/share-image.png に接続します。サービスは既存の匿名公開記事APIとFlutterの /index.html を読みます。公開済み記事の本文に自社の公開画像がある場合はそれを優先し、画像がなければタイトル入りの1200×630のPNGを生成します。

## 検証

bash services/blog-share-cards/build-image.sh blog-share-cards で作ったイメージで python -B -m unittest test_server.py を実行します。公開後は2記事の生のHTMLから og:image と twitter:image を読み、画像の内容が異なることを照合します。アプリの起動、欠番の404、公開記事API障害時のFlutterシェル応答も検証します。