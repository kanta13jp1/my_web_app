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
}
