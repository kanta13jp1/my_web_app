import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/auth_callback_url.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AuthCallbackUrl.cleanedRelativeUrl (MY-WEB-APP-D)', () {
    test('removes a used PKCE code once the user is signed in', () {
      expect(
        AuthCallbackUrl.cleanedRelativeUrl(
          Uri.parse(
            'https://my-web-app-b67f4.web.app/?code=e8ae6504-f44f-41a9-8f80-c8b7e0bd51c2',
          ),
          hasSession: true,
        ),
        '/',
      );
    });

    test('keeps other query parameters and the fragment', () {
      expect(
        AuthCallbackUrl.cleanedRelativeUrl(
          Uri.parse(
            'https://example.com/login?next=%2Fshop&code=abc&lp_intent=trial#top',
          ),
          hasSession: true,
        ),
        '/login?next=%2Fshop&lp_intent=trial#top',
      );
    });

    test('leaves the URL alone when signed out or without a code', () {
      expect(
        AuthCallbackUrl.cleanedRelativeUrl(
          Uri.parse('https://example.com/?code=abc'),
          hasSession: false,
        ),
        isNull,
      );
      expect(
        AuthCallbackUrl.cleanedRelativeUrl(
          Uri.parse('https://example.com/?ref=ABC'),
          hasSession: true,
        ),
        isNull,
      );
    });
  });

  group('AuthCallbackUrl.isStaleCallbackError', () {
    const verifierMissing = AuthException(
      'Code verifier could not be found in local storage.',
    );

    test('treats a missing verifier as stale only when already signed in', () {
      expect(
        AuthCallbackUrl.isStaleCallbackError(verifierMissing, hasSession: true),
        isTrue,
      );
      expect(
        AuthCallbackUrl.isStaleCallbackError(
          verifierMissing,
          hasSession: false,
        ),
        isFalse,
      );
    });

    test('does not hide other auth errors', () {
      expect(
        AuthCallbackUrl.isStaleCallbackError(
          const AuthException('Invalid Refresh Token: Already Used'),
          hasSession: true,
        ),
        isFalse,
      );
      expect(
        AuthCallbackUrl.isStaleCallbackError(
          StateError('code verifier'),
          hasSession: true,
        ),
        isFalse,
      );
    });
  });

  group('AuthCallbackUrl missing verifier (link opened in another browser)',
      () {
    const verifierMissing = AuthException(
      'Code verifier could not be found in local storage.',
    );

    test('recognises only the missing-verifier auth error', () {
      expect(AuthCallbackUrl.isMissingVerifierError(verifierMissing), isTrue);
      expect(
        AuthCallbackUrl.isMissingVerifierError(
          const AuthException('invalid_grant code_verifier mismatch'),
        ),
        isFalse,
      );
      expect(
        AuthCallbackUrl.isMissingVerifierError(
          StateError('Code verifier could not be found'),
        ),
        isFalse,
      );
    });

    test('drops the unusable code even when signed out', () {
      expect(
        AuthCallbackUrl.unusableCodeRelativeUrl(
          Uri.parse(
            'https://my-web-app-b67f4.web.app/?code=c37f61c4-ca0d-4f90-ad65-b9ad646b792f',
          ),
          error: verifierMissing,
        ),
        '/',
      );
      expect(
        AuthCallbackUrl.unusableCodeRelativeUrl(
          Uri.parse('https://example.com/?code=abc&lp_intent=trial'),
          error: const AuthException('Invalid Refresh Token: Already Used'),
        ),
        isNull,
      );
    });
  });

  group('AuthCallbackUrl token_hash email links', () {
    test('reads email, magiclink and signup links', () {
      final email = AuthCallbackUrl.emailTokenHashCallback(
        Uri.parse('https://example.com/?token_hash=pkce_abc&type=email'),
      );
      expect(email?.tokenHash, 'pkce_abc');
      expect(email?.type, OtpType.email);
      expect(
        AuthCallbackUrl.emailTokenHashCallback(
          Uri.parse('https://example.com/?token_hash=t&type=magiclink'),
        )?.type,
        OtpType.magiclink,
      );
      expect(
        AuthCallbackUrl.emailTokenHashCallback(
          Uri.parse('https://example.com/?token_hash=t&type=signup'),
        )?.type,
        OtpType.signup,
      );
      expect(
        AuthCallbackUrl.emailTokenHashCallback(
          Uri.parse('https://example.com/?token_hash=t'),
        )?.type,
        OtpType.email,
      );
    });

    test('ignores other links and other OTP types', () {
      expect(
        AuthCallbackUrl.emailTokenHashCallback(
          Uri.parse('https://example.com/?type=email'),
        ),
        isNull,
      );
      expect(
        AuthCallbackUrl.emailTokenHashCallback(
          Uri.parse('https://example.com/?token_hash=t&type=recovery'),
        ),
        isNull,
      );
    });

    test('verifies when signed out and strips the link parameters', () async {
      final verified = <EmailTokenHashCallback>[];
      final replaced = <String>[];
      await AuthCallbackUrl.completeEmailTokenHashSignIn(
        hasSession: false,
        currentUri: Uri.parse(
          'https://example.com/?token_hash=t1&type=email&lp_intent=trial',
        ),
        verify: (callback) async => verified.add(callback),
        onError: (error) => fail('unexpected error: $error'),
        replaceUrl: replaced.add,
      );
      expect(verified.single.tokenHash, 't1');
      expect(replaced, ['/?lp_intent=trial']);
    });

    test('does not spend the link when already signed in', () async {
      var verifyCalls = 0;
      final replaced = <String>[];
      await AuthCallbackUrl.completeEmailTokenHashSignIn(
        hasSession: true,
        currentUri: Uri.parse('https://example.com/?token_hash=t1&type=email'),
        verify: (_) async => verifyCalls++,
        onError: (error) => fail('unexpected error: $error'),
        replaceUrl: replaced.add,
      );
      expect(verifyCalls, 0);
      expect(replaced, ['/']);
    });

    test('passes an expired link error on and still strips it', () async {
      final errors = <Object>[];
      final replaced = <String>[];
      await AuthCallbackUrl.completeEmailTokenHashSignIn(
        hasSession: false,
        currentUri: Uri.parse('https://example.com/?token_hash=t1&type=email'),
        verify: (_) async => throw const AuthException(
          'Email link is invalid or has expired',
          code: 'otp_expired',
        ),
        onError: errors.add,
        replaceUrl: replaced.add,
      );
      expect(errors.single, isA<AuthException>());
      expect(replaced, ['/']);
    });

    test('does nothing without a token_hash', () async {
      final replaced = <String>[];
      await AuthCallbackUrl.completeEmailTokenHashSignIn(
        hasSession: false,
        currentUri: Uri.parse('https://example.com/?type=email'),
        verify: (_) async => fail('should not verify'),
        onError: (error) => fail('unexpected error: $error'),
        replaceUrl: replaced.add,
      );
      expect(replaced, isEmpty);
    });
  });
}
