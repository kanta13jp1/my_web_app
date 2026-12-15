import 'package:supabase_flutter/supabase_flutter.dart';

import 'browser_url_replace.dart';

/// Supabase の PKCE ログイン (Google / Magic Link) で戻ってきた `?code=` を扱う。
///
/// supabase_flutter は Web で起動するたびに URL の `?code=` を見て
/// `exchangeCodeForSession` を呼ぶ。交換が成功すると端末内の code verifier は
/// 消えるが、アプリはアドレスバーから `code` を外していなかった。そのため
/// 同じ URL を再読み込み (F5 / 更新バナー / タブ復元) するたびに
/// 「Code verifier could not be found in local storage.」が起き、Sentry に
/// fatal として届いていた (MY-WEB-APP-D)。
class AuthCallbackUrl {
  const AuthCallbackUrl._();

  static const String codeParameter = 'code';

  /// ログイン済みで URL に使用済みの `code` が残っているとき、`code` だけを
  /// 外した相対 URL (path + query + fragment) を返す。外す必要が無ければ null。
  ///
  /// 未ログインのときは残す。交換に失敗した URL では画面側の案内
  /// (LandingOAuthCallbackFailure) を優先するため。
  static String? cleanedRelativeUrl(Uri uri, {required bool hasSession}) {
    if (!hasSession) return null;
    if (!uri.queryParameters.containsKey(codeParameter)) return null;

    final remaining = <String, List<String>>{
      for (final entry in uri.queryParametersAll.entries)
        if (entry.key != codeParameter) entry.key: entry.value,
    };
    final cleaned = Uri(
      path: uri.path.isEmpty ? '/' : uri.path,
      queryParameters: remaining.isEmpty ? null : remaining,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    );
    return cleaned.toString();
  }

  /// 使用済みの code verifier が見つからないだけのエラーで、すでに
  /// ログイン済みなら、再読み込みで起きた無害なものとして扱う。
  static bool isStaleCallbackError(Object error, {required bool hasSession}) {
    if (!hasSession) return false;
    if (error is! AuthException) return false;
    return error.message.toLowerCase().contains('code verifier');
  }

  /// `Supabase.initialize` の直後 (URL の code 交換が済んだ後) に呼ぶ。
  static void clearUsedCodeFromAddressBar({
    required bool hasSession,
    Uri? currentUri,
  }) {
    final cleaned = cleanedRelativeUrl(
      currentUri ?? Uri.base,
      hasSession: hasSession,
    );
    if (cleaned == null) return;
    replaceBrowserUrl(cleaned);
  }
}
