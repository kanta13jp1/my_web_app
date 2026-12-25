import 'package:flutter/foundation.dart';

enum LandingOAuthCallbackFailureCategory {
  cancelled,
  rateLimited,
  providerConfiguration,
  redirectConfiguration,
  callbackExchange,
  unknown,
}

/// 画面に出す案内の種類。分析用の [LandingOAuthCallbackFailureCategory] とは
/// 別に持ち、Google 以外 (メールのリンク) の失敗で Google の案内を出さない。
enum LandingAuthFailureKind {
  /// Google ログインの戻りで失敗した (従来どおりの案内)。
  google,

  /// メールのリンクが、送信したのとは別のブラウザで開かれ、端末内に
  /// code verifier が無かった (MY-WEB-APP-D, 2026-12-19 iPhone)。
  linkOpenedInOtherBrowser,

  /// メールのリンクが期限切れ、または使用済み。
  emailLinkExpired,

  /// `#token_hash=` のメールのリンクで、通信エラーなどによりログインを
  /// 完了できなかった。リンクはまだ使える場合がある。
  emailLinkNotCompleted,
}

@immutable
class LandingOAuthCallbackFailure {
  const LandingOAuthCallbackFailure({
    required this.category,
    required this.userMessage,
    this.kind = LandingAuthFailureKind.google,
  });

  final LandingOAuthCallbackFailureCategory category;
  final String userMessage;
  final LandingAuthFailureKind kind;

  /// メールのリンクの失敗か (Google の再試行より、リンクの再送を先に出す)。
  bool get isEmailLinkFailure => kind != LandingAuthFailureKind.google;

  String get heading =>
      isEmailLinkFailure ? 'ログインを完了できませんでした' : 'Google登録を完了できませんでした';

  static LandingOAuthCallbackFailure? _pendingStartupFailure;

  static void captureStartupError(Object error) {
    _pendingStartupFailure ??= fromError(error);
  }

  static LandingOAuthCallbackFailure? takePendingStartupError() {
    final pending = _pendingStartupFailure;
    _pendingStartupFailure = null;
    return pending;
  }

  @visibleForTesting
  static void resetStartupErrorForTest() {
    _pendingStartupFailure = null;
  }

  static LandingOAuthCallbackFailure fromError(Object error) {
    final signal = error.toString().toLowerCase();
    final emailLinkKind = _emailLinkKind(signal);
    if (emailLinkKind != null) {
      return LandingOAuthCallbackFailure(
        category: LandingOAuthCallbackFailureCategory.callbackExchange,
        userMessage: _emailLinkMessageFor(emailLinkKind),
        kind: emailLinkKind,
      );
    }
    final category = _classify(signal);
    return LandingOAuthCallbackFailure(
      category: category,
      userMessage: _messageFor(category),
    );
  }

  static LandingOAuthCallbackFailure? fromUri(Uri? uri) {
    if (uri == null) {
      return null;
    }

    final parameters = <String, String>{...uri.queryParameters};
    final fragment = uri.fragment.trim();
    if (fragment.isNotEmpty) {
      final queryStart = fragment.indexOf('?');
      final encoded = queryStart >= 0
          ? fragment.substring(queryStart + 1)
          : fragment.startsWith('#')
              ? fragment.substring(1)
              : fragment;
      try {
        parameters.addAll(Uri.splitQueryString(encoded));
      } on FormatException {
        // A malformed callback is still surfaced as an unknown OAuth failure.
      }
    }

    final safeCategory = _categoryFromSafeCode(
      parameters['oauth_callback_failure']?.trim().toLowerCase(),
    );
    if (safeCategory != null) {
      return LandingOAuthCallbackFailure(
        category: safeCategory,
        userMessage: _messageFor(safeCategory),
      );
    }

    final error = parameters['error']?.trim() ?? '';
    final code = parameters['error_code']?.trim() ?? '';
    final description = parameters['error_description']?.trim() ?? '';
    if (error.isEmpty && code.isEmpty && description.isEmpty) {
      return null;
    }

    final signal = '$error $code $description'.toLowerCase();
    final category = _classify(signal);
    return LandingOAuthCallbackFailure(
      category: category,
      userMessage: _messageFor(category),
    );
  }

  static LandingAuthFailureKind? _emailLinkKind(String signal) {
    // supabase_flutter: "Code verifier could not be found in local storage."
    // (code_verifier の不一致 = invalid_grant は Google 側の扱いのまま)。
    if (signal.contains('code verifier') && signal.contains('not be found')) {
      return LandingAuthFailureKind.linkOpenedInOtherBrowser;
    }
    if (signal.contains('otp_expired') ||
        signal.contains('email link is invalid or has expired') ||
        signal.contains('token has expired or is invalid')) {
      return LandingAuthFailureKind.emailLinkExpired;
    }
    if (signal.contains('email_link_sign_in_failed')) {
      return LandingAuthFailureKind.emailLinkNotCompleted;
    }
    return null;
  }

  static String _emailLinkMessageFor(LandingAuthFailureKind kind) {
    switch (kind) {
      case LandingAuthFailureKind.linkOpenedInOtherBrowser:
        return 'メールのリンクが、送信したのとは別のブラウザ（メールアプリ内のブラウザなど）で開かれました。'
            'このブラウザでもう一度リンクを送るか、Googleで続けてください。';
      case LandingAuthFailureKind.emailLinkExpired:
        return 'メールのリンクが期限切れか、すでに使われています。もう一度リンクを送ってください。';
      case LandingAuthFailureKind.emailLinkNotCompleted:
        return '通信の状態によりログインを完了できませんでした。'
            '電波の良い場所でメールのリンクをもう一度開くか、リンクを送り直してください。';
      case LandingAuthFailureKind.google:
        return _messageFor(LandingOAuthCallbackFailureCategory.unknown);
    }
  }

  static LandingOAuthCallbackFailureCategory _classify(String signal) {
    if (signal.contains('access_denied') ||
        signal.contains('cancelled') ||
        signal.contains('canceled') ||
        signal.contains('user denied')) {
      return LandingOAuthCallbackFailureCategory.cancelled;
    }
    if (signal.contains('rate_limit') ||
        signal.contains('too many requests') ||
        signal.contains('429')) {
      return LandingOAuthCallbackFailureCategory.rateLimited;
    }
    if (signal.contains('provider_disabled') ||
        signal.contains('provider is not enabled') ||
        signal.contains('unsupported provider')) {
      return LandingOAuthCallbackFailureCategory.providerConfiguration;
    }
    if (signal.contains('redirect') || signal.contains('callback url')) {
      return LandingOAuthCallbackFailureCategory.redirectConfiguration;
    }
    if (signal.contains('flow_state') ||
        signal.contains('pkce') ||
        signal.contains('code verifier') ||
        signal.contains('code_verifier') ||
        signal.contains('code exchange') ||
        signal.contains('exchange external code') ||
        signal.contains('unable to exchange') ||
        signal.contains('oauth state') ||
        signal.contains('oauth_state') ||
        signal.contains('invalid_grant')) {
      return LandingOAuthCallbackFailureCategory.callbackExchange;
    }
    return LandingOAuthCallbackFailureCategory.unknown;
  }

  static LandingOAuthCallbackFailureCategory? _categoryFromSafeCode(
    String? code,
  ) {
    return switch (code) {
      'cancelled' => LandingOAuthCallbackFailureCategory.cancelled,
      'rate_limit' => LandingOAuthCallbackFailureCategory.rateLimited,
      'provider_config' =>
        LandingOAuthCallbackFailureCategory.providerConfiguration,
      'redirect' => LandingOAuthCallbackFailureCategory.redirectConfiguration,
      'callback_exchange' =>
        LandingOAuthCallbackFailureCategory.callbackExchange,
      'unknown' => LandingOAuthCallbackFailureCategory.unknown,
      _ => null,
    };
  }

  static String _messageFor(
    LandingOAuthCallbackFailureCategory category,
  ) {
    switch (category) {
      case LandingOAuthCallbackFailureCategory.cancelled:
        return 'Google登録は完了していません。もう一度試すか、Magic Linkで続けられます。';
      case LandingOAuthCallbackFailureCategory.rateLimited:
        return 'Google登録の試行が続いたため、一時的に完了できません。少し待つか、Magic Linkで続けてください。';
      case LandingOAuthCallbackFailureCategory.providerConfiguration:
      case LandingOAuthCallbackFailureCategory.redirectConfiguration:
      case LandingOAuthCallbackFailureCategory.callbackExchange:
        return '現在Google登録を完了できません。Magic Linkならメール1通で続けられます。';
      case LandingOAuthCallbackFailureCategory.unknown:
        return 'Google登録を完了できませんでした。もう一度試すか、Magic Linkで続けてください。';
    }
  }
}
