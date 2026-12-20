import 'package:flutter/foundation.dart';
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
    return _withoutCode(uri);
  }

  static String? _withoutCode(Uri uri) {
    if (!uri.queryParameters.containsKey(codeParameter)) return null;
    return _withoutParameters(uri, const {codeParameter});
  }

  static String _withoutParameters(Uri uri, Set<String> names) {
    final remaining = <String, List<String>>{
      for (final entry in uri.queryParametersAll.entries)
        if (!names.contains(entry.key)) entry.key: entry.value,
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

  /// 端末内に code verifier が無くて交換できなかったエラーか。
  ///
  /// メールのリンクを、送信したのとは別のブラウザ (iPhone のメールアプリ内
  /// ブラウザ、既定ブラウザが違う、シークレットタブなど) で開くと起きる。
  /// verifier は送信したブラウザの localStorage にしか無いため、この URL は
  /// このブラウザでは二度と使えない。
  static bool isMissingVerifierError(Object error) {
    if (error is! AuthException) return false;
    final message = error.message.toLowerCase();
    return message.contains('code verifier') &&
        message.contains('not be found');
  }

  /// 未ログインで verifier が無く交換できなかった `code` を外した相対 URL。
  /// 残すと再読み込みのたびに同じ失敗が起き、紹介コードとしても読まれる。
  static String? unusableCodeRelativeUrl(Uri uri, {required Object error}) {
    if (!isMissingVerifierError(error)) return null;
    return _withoutCode(uri);
  }

  /// 起動時の認証エラーを受けたときに呼ぶ。
  static void clearUnusableCodeFromAddressBar({
    required Object error,
    Uri? currentUri,
  }) {
    final cleaned = unusableCodeRelativeUrl(
      currentUri ?? Uri.base,
      error: error,
    );
    if (cleaned == null) return;
    replaceBrowserUrl(cleaned);
  }

  static const String tokenHashParameter = 'token_hash';
  static const String typeParameter = 'type';

  static const Map<String, OtpType> _emailLinkTypes = {
    'email': OtpType.email,
    'magiclink': OtpType.magiclink,
    'signup': OtpType.signup,
  };

  /// `?token_hash=...&type=email` 形式のメールのリンクを読む。
  ///
  /// PKCE の `?code=` と違い、送信したブラウザの code verifier を要らないため、
  /// 別のブラウザやメールアプリ内で開いてもログインできる。Supabase の
  /// メールテンプレートをこの形式に切り替えたときに使われる (切り替えるまでは
  /// このパラメータが来ないので何もしない)。
  static EmailTokenHashCallback? emailTokenHashCallback(Uri uri) {
    final tokenHash = uri.queryParameters[tokenHashParameter]?.trim() ?? '';
    if (tokenHash.isEmpty) return null;
    final type = _emailLinkTypes[
        uri.queryParameters[typeParameter]?.trim().toLowerCase() ?? 'email'];
    if (type == null) return null;
    return EmailTokenHashCallback(tokenHash: tokenHash, type: type);
  }

  /// token_hash 形式のリンクでログインし、アドレスバーから外す。
  ///
  /// `Supabase.initialize` の直後、アプリを描画する前に呼ぶ。失敗は
  /// [onError] に渡し (画面の案内用)、例外は投げない。
  static Future<void> completeEmailTokenHashSignIn({
    required bool hasSession,
    required Future<void> Function(EmailTokenHashCallback callback) verify,
    required void Function(Object error) onError,
    Uri? currentUri,
    void Function(String relativeUrl) replaceUrl = replaceBrowserUrl,
  }) async {
    final uri = currentUri ?? Uri.base;
    final callback = emailTokenHashCallback(uri);
    if (callback == null) return;
    try {
      // すでにログイン済みなら使い捨てのリンクを消費しない。
      if (!hasSession) {
        await verify(callback);
      }
    } on AuthException catch (error) {
      onError(error);
    } finally {
      replaceUrl(
        _withoutParameters(uri, const {tokenHashParameter, typeParameter}),
      );
    }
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

@immutable
class EmailTokenHashCallback {
  const EmailTokenHashCallback({required this.tokenHash, required this.type});

  final String tokenHash;
  final OtpType type;
}
