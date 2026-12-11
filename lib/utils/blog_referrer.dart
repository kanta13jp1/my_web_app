// 閲覧計測用に参照元 URL を取得する。Web 以外では空文字を返す。
export 'blog_referrer/blog_referrer_stub.dart'
    if (dart.library.js_interop) 'blog_referrer/blog_referrer_web.dart';
