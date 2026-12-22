import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/auth_callback_url.dart';
import 'package:my_web_app/services/landing_oauth_callback_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('returns null for a normal landing URL', () {
    expect(
      LandingOAuthCallbackFailure.fromUri(
        Uri.parse('https://example.com/?utm_source=x'),
      ),
      isNull,
    );
  });

  test('classifies a cancelled Google callback without retaining details', () {
    final failure = LandingOAuthCallbackFailure.fromUri(
      Uri.parse(
        'https://example.com/#error=access_denied'
        '&error_code=user_cancelled_authorization'
        '&error_description=private%40example.com+cancelled',
      ),
    );

    expect(
      failure?.category,
      LandingOAuthCallbackFailureCategory.cancelled,
    );
    expect(failure?.userMessage, isNot(contains('private@example.com')));
  });

  test('classifies callback configuration and exchange failures', () {
    expect(
      LandingOAuthCallbackFailure.fromUri(
        Uri.parse(
          'https://example.com/?error=server_error'
          '&error_description=redirect+URI+mismatch',
        ),
      )?.category,
      LandingOAuthCallbackFailureCategory.redirectConfiguration,
    );
    expect(
      LandingOAuthCallbackFailure.fromUri(
        Uri.parse(
          'https://example.com/#error=server_error'
          '&error_code=flow_state_not_found',
        ),
      )?.category,
      LandingOAuthCallbackFailureCategory.callbackExchange,
    );
    expect(
      LandingOAuthCallbackFailure.fromUri(
        Uri.parse(
          'https://example.com/#error=server_error'
          '&error_description=Unable+to+exchange+external+code',
        ),
      )?.category,
      LandingOAuthCallbackFailureCategory.callbackExchange,
    );
  });

  test('accepts the browser-sanitized callback category', () {
    final failure = LandingOAuthCallbackFailure.fromUri(
      Uri.parse(
        'https://example.com/?oauth_callback_failure=callback_exchange',
      ),
    );

    expect(
      failure?.category,
      LandingOAuthCallbackFailureCategory.callbackExchange,
    );
    expect(failure?.userMessage, isNot(contains('oauth')));
  });

  test('classifies rate limits and provider configuration failures', () {
    expect(
      LandingOAuthCallbackFailure.fromUri(
        Uri.parse(
          'https://example.com/#error=temporarily_unavailable'
          '&error_code=over_request_rate_limit',
        ),
      )?.category,
      LandingOAuthCallbackFailureCategory.rateLimited,
    );
    expect(
      LandingOAuthCallbackFailure.fromUri(
        Uri.parse(
          'https://example.com/#error=server_error'
          '&error_code=provider_disabled',
        ),
      )?.category,
      LandingOAuthCallbackFailureCategory.providerConfiguration,
    );
  });

  group('fromError and startup capture', () {
    tearDown(LandingOAuthCallbackFailure.resetStartupErrorForTest);

    test('classifies PKCE and OAuth exchange stream errors without PII', () {
      final pkceFailure = LandingOAuthCallbackFailure.fromError(
        Exception('Code verifier could not be found in storage.'),
      );
      expect(
        pkceFailure.category,
        LandingOAuthCallbackFailureCategory.callbackExchange,
      );
      expect(pkceFailure.userMessage, isNot(contains('verifier')));

      expect(
        LandingOAuthCallbackFailure.fromError(
          Exception('bad_oauth_state while validating callback'),
        ).category,
        LandingOAuthCallbackFailureCategory.callbackExchange,
      );
      expect(
        LandingOAuthCallbackFailure.fromError(
          Exception('access_denied for private@example.com'),
        ).userMessage,
        isNot(contains('private@example.com')),
      );
      expect(
        LandingOAuthCallbackFailure.fromError(
          Exception('redirect URI mismatch'),
        ).category,
        LandingOAuthCallbackFailureCategory.redirectConfiguration,
      );
      expect(
        LandingOAuthCallbackFailure.fromError(
          Exception('HTTP 429 rate_limit exceeded'),
        ).category,
        LandingOAuthCallbackFailureCategory.rateLimited,
      );
    });

    test('a missing verifier is an email link opened in another browser', () {
      final failure = LandingOAuthCallbackFailure.fromError(
        const AuthException(
          'Code verifier could not be found in local storage.',
        ),
      );
      expect(
        failure.category,
        LandingOAuthCallbackFailureCategory.callbackExchange,
      );
      expect(failure.kind, LandingAuthFailureKind.linkOpenedInOtherBrowser);
      expect(failure.isEmailLinkFailure, isTrue);
      expect(failure.heading, isNot(contains('Google')));
      expect(failure.userMessage, contains('別のブラウザ'));
      expect(failure.userMessage, isNot(contains('Google登録')));
    });

    test('an expired email link gets its own message', () {
      final failure = LandingOAuthCallbackFailure.fromError(
        const AuthException(
          'Email link is invalid or has expired',
          code: 'otp_expired',
        ),
      );
      expect(failure.kind, LandingAuthFailureKind.emailLinkExpired);
      expect(failure.userMessage, contains('期限切れ'));
    });

    test('token_hash link network failures get their own email wording', () {
      final failure = LandingOAuthCallbackFailure.fromError(
        const EmailLinkSignInException(FormatException('offline')),
      );
      expect(failure.kind, LandingAuthFailureKind.emailLinkNotCompleted);
      expect(failure.isEmailLinkFailure, isTrue);
      expect(failure.heading, 'ログインを完了できませんでした');
      expect(failure.userMessage, contains('メールのリンクをもう一度開く'));
    });

    test('token_hash verify errors for a used link read as expired', () {
      final failure = LandingOAuthCallbackFailure.fromError(
        const AuthException('Token has expired or is invalid'),
      );
      expect(failure.kind, LandingAuthFailureKind.emailLinkExpired);
    });

    test('Google failures keep the Google wording', () {
      final failure = LandingOAuthCallbackFailure.fromError(
        Exception('invalid_grant code_verifier mismatch'),
      );
      expect(failure.kind, LandingAuthFailureKind.google);
      expect(failure.isEmailLinkFailure, isFalse);
      expect(failure.heading, 'Google登録を完了できませんでした');
    });

    test('captures and consumes startup auth error once', () {
      LandingOAuthCallbackFailure.captureStartupError(
        Exception('invalid_grant code_verifier mismatch'),
      );
      final first = LandingOAuthCallbackFailure.takePendingStartupError();
      expect(
        first?.category,
        LandingOAuthCallbackFailureCategory.callbackExchange,
      );
      expect(LandingOAuthCallbackFailure.takePendingStartupError(), isNull);
    });
  });
}
