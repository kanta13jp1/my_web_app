import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/utils/error_reporter.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('ignores WebGL texStorage2D errors from old Mobile Safari', () {
    expect(
      ErrorReporter.isIgnorableWebGlTexStorageError(
        "NoSuchMethodError: method not found: 'texStorage2D'",
      ),
      isTrue,
    );
    expect(
      ErrorReporter.isIgnorableWebGlTexStorageError('unrelated error'),
      isFalse,
    );
  });

  test(
    'ignores Flutter web focus traversal layout errors from current release',
    () {
      const message =
          'Bad state: RenderBox was not laid out: minified:azD#35b6f';
      final currentReleaseStack = StackTrace.fromString('''
at Object.aX (https://my-web-app-b67f4.web.app/main.dart.js:3974:30)
at azD.gO (https://my-web-app-b67f4.web.app/main.dart.js:118967:18)
at azD.gng (https://my-web-app-b67f4.web.app/main.dart.js:118968:18)
at iu.ge3 (https://my-web-app-b67f4.web.app/main.dart.js:135700:45)
at Object.egE (https://my-web-app-b67f4.web.app/main.dart.js:29573:5)
at Object.dJ8 (https://my-web-app-b67f4.web.app/main.dart.js:29537:5)
at bs8.alY (https://my-web-app-b67f4.web.app/main.dart.js:136158:11)
at bs8.aG3 (https://my-web-app-b67f4.web.app/main.dart.js:136162:22)
at aiq.aVg (https://my-web-app-b67f4.web.app/main.dart.js:150561:45)
at a82.atO (https://my-web-app-b67f4.web.app/main.dart.js:132893:52)
''');
      final previousReleaseStack = StackTrace.fromString('''
at Object.aW (https://my-web-app-b67f4.web.app/main.dart.js:3974:30)
at azw.gN (https://my-web-app-b67f4.web.app/main.dart.js:118480:18)
at azw.gng (https://my-web-app-b67f4.web.app/main.dart.js:118481:18)
at ir.ge3 (https://my-web-app-b67f4.web.app/main.dart.js:135213:45)
at Object.efG (https://my-web-app-b67f4.web.app/main.dart.js:29571:5)
at Object.dIe (https://my-web-app-b67f4.web.app/main.dart.js:29535:5)
at brF.alP (https://my-web-app-b67f4.web.app/main.dart.js:135786:11)
at brF.aFP (https://my-web-app-b67f4.web.app/main.dart.js:135790:22)
at ail.aUW (https://my-web-app-b67f4.web.app/main.dart.js:150265:45)
at a8_.atB (https://my-web-app-b67f4.web.app/main.dart.js:132591:52)
''');

      for (final stack in [currentReleaseStack, previousReleaseStack]) {
        expect(
          ErrorReporter.instance
              .isIgnorableFlutterWebFocusTraversalLayoutErrorForTesting(
            message,
            stack,
          ),
          isTrue,
        );
      }
    },
  );

  test('does not ignore unrelated RenderBox layout errors', () {
    const message = 'Bad state: RenderBox was not laid out: RenderFlex#1234';
    final stack = StackTrace.fromString('''
at Object.throwError (main.dart.js:1:1)
at CalendarEventsPage.build (main.dart.js:2:1)
at RenderFlex.performLayout (main.dart.js:3:1)
''');

    expect(
      ErrorReporter.instance
          .isIgnorableFlutterWebFocusTraversalLayoutErrorForTesting(
        message,
        stack,
      ),
      isFalse,
    );
  });

  group('Flutter web ink hover null errors (release 1.0.2730)', () {
    const message = 'Null check operator used on a null value';

    // MY-WEB-APP-Q (event 0fdc1d7c): FlutterError via the scheduler.
    final schedulerStackQ = StackTrace.fromString(r'''
at a4_.aVg (https://my-web-app-b67f4.web.app/main.dart.js:125433:3)
at cmP.et0 (https://my-web-app-b67f4.web.app/main.dart.js:126038:3)
at d1b.$1 (https://my-web-app-b67f4.web.app/main.dart.js:177222:24)
at aB6.c5f (https://my-web-app-b67f4.web.app/main.dart.js:187244:42)
at Hh.bT6 (https://my-web-app-b67f4.web.app/main.dart.js:180047:26)
at bvg.bT6 (https://my-web-app-b67f4.web.app/main.dart.js:180050:3)
at aEa.bbG (https://my-web-app-b67f4.web.app/main.dart.js:177214:7)
at aEa.bbG (https://my-web-app-b67f4.web.app/main.dart.js:191523:3)
at aEa.d43 (https://my-web-app-b67f4.web.app/main.dart.js:177203:13)
at tear_off.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:4222:65)
at aEa.byU (https://my-web-app-b67f4.web.app/main.dart.js:186628:7)
at aEa.byT (https://my-web-app-b67f4.web.app/main.dart.js:186632:22)
at aEa.aPW (https://my-web-app-b67f4.web.app/main.dart.js:186617:3)
at aEa.d1J (https://my-web-app-b67f4.web.app/main.dart.js:186589:10)
at tear_off.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:4221:79)
at Object.hyA (https://my-web-app-b67f4.web.app/main.dart.js:5889:9)
at bld.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:499250:66)
at buK.v7 (https://my-web-app-b67f4.web.app/main.dart.js:132007:12)
at buK.RN (https://my-web-app-b67f4.web.app/main.dart.js:131982:10)
at Object.J0 (https://my-web-app-b67f4.web.app/main.dart.js:1220:8)
at cu4.$1 (https://my-web-app-b67f4.web.app/main.dart.js:121635:3)
at bHO.Fs (https://my-web-app-b67f4.web.app/main.dart.js:132110:33)
at h1I.$1 (https://my-web-app-b67f4.web.app/main.dart.js:132127:12)
at iWc (https://my-web-app-b67f4.web.app/main.dart.js:8489:29)
at <fn> (https://my-web-app-b67f4.web.app/main.dart.js:8475:43)
''');

    // MY-WEB-APP-R (event 2f290ee2): FlutterError via the scheduler.
    final schedulerStackR = StackTrace.fromString(r'''
at a4_.aTI (https://my-web-app-b67f4.web.app/main.dart.js:125818:81)
at d5H.$0 (https://my-web-app-b67f4.web.app/main.dart.js:125265:3)
at cmP.bvd (https://my-web-app-b67f4.web.app/main.dart.js:125946:3)
at cmP.et0 (https://my-web-app-b67f4.web.app/main.dart.js:126046:17)
at d1b.$1 (https://my-web-app-b67f4.web.app/main.dart.js:177222:24)
at aB6.c5f (https://my-web-app-b67f4.web.app/main.dart.js:187244:42)
at Hh.bT6 (https://my-web-app-b67f4.web.app/main.dart.js:180047:26)
at bvg.bT6 (https://my-web-app-b67f4.web.app/main.dart.js:180050:3)
at aEa.bbG (https://my-web-app-b67f4.web.app/main.dart.js:177214:7)
at aEa.bbG (https://my-web-app-b67f4.web.app/main.dart.js:191523:3)
at aEa.d43 (https://my-web-app-b67f4.web.app/main.dart.js:177203:13)
at tear_off.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:4222:65)
at aEa.byU (https://my-web-app-b67f4.web.app/main.dart.js:186628:7)
at aEa.byT (https://my-web-app-b67f4.web.app/main.dart.js:186632:22)
at aEa.aPW (https://my-web-app-b67f4.web.app/main.dart.js:186617:3)
at aEa.d1J (https://my-web-app-b67f4.web.app/main.dart.js:186589:10)
at tear_off.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:4221:79)
at Object.hyA (https://my-web-app-b67f4.web.app/main.dart.js:5889:9)
at bld.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:499250:66)
at buK.v7 (https://my-web-app-b67f4.web.app/main.dart.js:132007:12)
at buK.RN (https://my-web-app-b67f4.web.app/main.dart.js:131982:10)
at Object.J0 (https://my-web-app-b67f4.web.app/main.dart.js:1220:8)
at cu4.$1 (https://my-web-app-b67f4.web.app/main.dart.js:121635:3)
at bHO.Fs (https://my-web-app-b67f4.web.app/main.dart.js:132110:33)
at h1I.$1 (https://my-web-app-b67f4.web.app/main.dart.js:132127:12)
at iWc (https://my-web-app-b67f4.web.app/main.dart.js:8489:29)
at <fn> (https://my-web-app-b67f4.web.app/main.dart.js:8475:43)
''');

    // MY-WEB-APP-S (event f8c2a6d7): runZonedGuarded, no FlutterErrorDetails.
    final zonedStackS = StackTrace.fromString(r'''
at M9.d2 (https://my-web-app-b67f4.web.app/main.dart.js:180219:13)
at bIK.d2 (https://my-web-app-b67f4.web.app/main.dart.js:206592:27)
at bld.iIE (https://my-web-app-b67f4.web.app/main.dart.js:35733:23)
at aR4.bPV (https://my-web-app-b67f4.web.app/main.dart.js:206499:29)
at aR4.cXe (https://my-web-app-b67f4.web.app/main.dart.js:206162:29)
at cOp.$1 (https://my-web-app-b67f4.web.app/main.dart.js:206504:16)
at cOp.$0 (https://my-web-app-b67f4.web.app/main.dart.js:206506:18)
at Object.hyA (https://my-web-app-b67f4.web.app/main.dart.js:5886:19)
at bld.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:499250:66)
at buK.v7 (https://my-web-app-b67f4.web.app/main.dart.js:132007:12)
at buK.RN (https://my-web-app-b67f4.web.app/main.dart.js:131982:10)
at evO.$0 (https://my-web-app-b67f4.web.app/main.dart.js:132056:20)
at Object.hyA (https://my-web-app-b67f4.web.app/main.dart.js:5889:9)
at bld.<fn> (https://my-web-app-b67f4.web.app/main.dart.js:499250:66)
at buK.v7 (https://my-web-app-b67f4.web.app/main.dart.js:132007:12)
at buK.RN (https://my-web-app-b67f4.web.app/main.dart.js:131982:10)
at evO.$0 (https://my-web-app-b67f4.web.app/main.dart.js:132056:20)
at Object.iZr (https://my-web-app-b67f4.web.app/main.dart.js:5789:5)
at bld.j0g (https://my-web-app-b67f4.web.app/main.dart.js:5791:7)
at eal.$1 (https://my-web-app-b67f4.web.app/main.dart.js:130548:3)
''');

    FlutterErrorDetails schedulerDetails(StackTrace stack) {
      return FlutterErrorDetails(
        exception: StateError(message),
        stack: stack,
        library: 'scheduler library',
        context: ErrorDescription('thrown during a scheduler callback'),
      );
    }

    test('ignores Q/R stacks delivered through the scheduler', () {
      for (final stack in [schedulerStackQ, schedulerStackR]) {
        expect(
          ErrorReporter.instance.isIgnorableFlutterWebInkHoverErrorForTesting(
            message,
            stack,
            details: schedulerDetails(stack),
          ),
          isTrue,
        );
      }
    });

    test('ignores the S stack captured without FlutterErrorDetails', () {
      expect(
        ErrorReporter.instance.isIgnorableFlutterWebInkHoverErrorForTesting(
          message,
          zonedStackS,
        ),
        isTrue,
      );
    });

    test('does not ignore the Q stack from an unrelated error route', () {
      final details = FlutterErrorDetails(
        exception: StateError(message),
        stack: schedulerStackQ,
        library: 'rendering library',
      );
      expect(
        ErrorReporter.instance.isIgnorableFlutterWebInkHoverErrorForTesting(
          message,
          schedulerStackQ,
          details: details,
        ),
        isFalse,
      );
    });

    test('does not ignore app null errors on the scheduler route', () {
      final appStack = StackTrace.fromString('''
at Object.throwError (main.dart.js:1:1)
at BlogPostPage.build (main.dart.js:2:1)
at BlogEngagementBar.build (main.dart.js:3:1)
''');
      // Shares only the generic async tail frames with Q/R; none of the
      // signature tokens are present, so the scheduler route alone must
      // not suppress it.
      final genericTailStack = StackTrace.fromString(r'''
at Object.hyA (https://my-web-app-b67f4.web.app/main.dart.js:5889:9)
at buK.v7 (https://my-web-app-b67f4.web.app/main.dart.js:132007:12)
at buK.RN (https://my-web-app-b67f4.web.app/main.dart.js:131982:10)
at cu4.$1 (https://my-web-app-b67f4.web.app/main.dart.js:121635:3)
at bHO.Fs (https://my-web-app-b67f4.web.app/main.dart.js:132110:33)
at iWc (https://my-web-app-b67f4.web.app/main.dart.js:8489:29)
''');
      for (final stack in [appStack, genericTailStack]) {
        expect(
          ErrorReporter.instance.isIgnorableFlutterWebInkHoverErrorForTesting(
            message,
            stack,
            details: schedulerDetails(stack),
          ),
          isFalse,
        );
      }
    });
  });

  test('validates Sentry DSN format and rejects malformed commands', () {
    expect(
      ErrorReporter.isValidSentryDsn(
        'https://abc123@o456.ingest.us.sentry.io/789',
      ),
      isTrue,
    );
    expect(ErrorReporter.isValidSentryDsn(''), isFalse);
    expect(
      ErrorReporter.isValidSentryDsn(
        'gh secret set SENTRY_AUTH_TOKEN --repo kanta13jp1/my_web_app',
      ),
      isFalse,
    );
    expect(
      ErrorReporter.isValidSentryDsn('https://sentry.io/123'),
      isFalse,
    );
  });

  test('buildSentryUser includes only opaque user ID and omits email PII', () {
    final user = ErrorReporter.buildSentryUser('synthetic-user-id');
    expect(user.id, 'synthetic-user-id');
    expect(user.email, isNull);
  });

  group('Client error PoC pipeline (#2768)', () {
    tearDown(() {
      ErrorReporter.instance.resetForTesting();
    });

    test('sanitizeMessage redacts emails, bearer tokens, and JWTs', () {
      const bearerHeader = 'Bearer ' 'sample_opaque_987';
      const jwtSample = 'eyJ' 'hbGciOiJIUzI1NiJ9.' 'payload123.sig456';
      const raw =
          'Failed for user@example.com with $bearerHeader and $jwtSample';
      final cleaned = ErrorReporter.sanitizeMessage(raw);
      expect(cleaned, isNot(contains('user@example.com')));
      expect(cleaned, isNot(contains('sample_opaque_987')));
      expect(cleaned, isNot(contains('payload123')));
      expect(cleaned, contains('[REDACTED_EMAIL]'));
      expect(cleaned, contains('Bearer [REDACTED]'));
      expect(cleaned, contains('[REDACTED_JWT]'));
    });

    test('buildTelemetryPayload creates structured non-public hub payload', () {
      final trace = StackTrace.fromString(
        List<String>.generate(10, (final i) => 'frame_$i').join('\n'),
      );
      final payload = ErrorReporter.buildTelemetryPayload(
        message: 'Checkout failed for alice@example.com',
        error: StateError('network timeout'),
        stackTrace: trace,
      );
      expect(payload['action'], 'feedback.submit');
      expect(payload['category'], 'bug');
      expect(payload['source'], 'auto_error_report');
      final msg = payload['message'] as String;
      expect(msg, startsWith('[自動エラー報告]'));
      expect(msg, contains('[REDACTED_EMAIL]'));
      expect(msg, contains('frame_5'));
      expect(msg, isNot(contains('frame_6')));
      expect(msg.length, lessThanOrEqualTo(2000));
    });

    test('dispatches PoC errors to Sentry & Supabase and enforces dedup/cap',
        () {
      final sentryEvents = <String>[];
      final hubPayloads = <Map<String, Object?>>[];
      ErrorReporter.instance.resetForTesting();
      ErrorReporter.instance.setTestSinks(
        sentrySink: (
          final message, {
          final Object? error,
          final StackTrace? stackTrace,
        }) {
          sentryEvents.add(message);
        },
        supabaseSink: hubPayloads.add,
        sentryEnabled: true,
        authenticated: true,
      );

      ErrorReporter.instance.report('First error user@example.com');
      ErrorReporter.instance.report('First error user@example.com');

      expect(sentryEvents.length, 1);
      expect(hubPayloads.length, 1);
      expect(sentryEvents.first, contains('[REDACTED_EMAIL]'));

      for (var i = 0; i < 12; i++) {
        ErrorReporter.instance.report('Distinct failure #$i');
      }
      final snap = ErrorReporter.instance.diagnosticSnapshot();
      expect(snap.sentryEnabled, isTrue);
      expect(snap.reportedCount, 10);
      expect(snap.suppressedDuplicateCount, 1);
      expect(snap.suppressedThrottleCount, 3);
      expect(hubPayloads.length, 10);
    });
  });

  group('auth state stream errors (MY-WEB-APP-D)', () {
    tearDown(() => ErrorReporter.instance.resetForTesting());

    test('reports a failed sign-in as a handled error when signed out', () {
      final sentryErrors = <Object?>[];
      final sentryMessages = <String>[];
      ErrorReporter.instance.resetForTesting();
      ErrorReporter.instance.setTestSinks(
        sentrySink: (
          final message, {
          final Object? error,
          final StackTrace? stackTrace,
        }) {
          sentryErrors.add(error);
          sentryMessages.add(message);
        },
        supabaseSink: (_) {},
        sentryEnabled: true,
        authenticated: false,
      );

      const error = AuthException(
        'Code verifier could not be found in local storage.',
      );
      ErrorReporter.instance.handleAuthStateErrorForTesting(
        error,
        StackTrace.empty,
      );

      expect(sentryErrors, <Object?>[error]);
      expect(sentryMessages, <String>[
        'Supabase auth: sign-in link opened in another browser',
      ]);
    });

    test('holds a token_hash link failure until Sentry is ready', () {
      final sentryMessages = <String>[];
      ErrorReporter.instance.resetForTesting();
      void sink(
        final String message, {
        final Object? error,
        final StackTrace? stackTrace,
      }) =>
          sentryMessages.add(message);
      ErrorReporter.instance.setTestSinks(
        sentrySink: sink,
        supabaseSink: (_) {},
        sentryEnabled: false,
      );

      ErrorReporter.instance.reportEmailLinkSignInFailure(
        const AuthException('Token has expired or is invalid'),
        StackTrace.empty,
      );
      expect(sentryMessages, isEmpty);

      ErrorReporter.instance.setTestSinks(
        sentrySink: sink,
        supabaseSink: (_) {},
        sentryEnabled: true,
      );
      ErrorReporter.instance.flushPendingEmailLinkFailureForTesting();
      ErrorReporter.instance.flushPendingEmailLinkFailureForTesting();

      expect(sentryMessages, <String>[
        'Supabase auth: email link sign-in failed',
      ]);
    });

    test('other signed-out auth errors keep the generic report', () {
      final sentryMessages = <String>[];
      ErrorReporter.instance.resetForTesting();
      ErrorReporter.instance.setTestSinks(
        sentrySink: (
          final message, {
          final Object? error,
          final StackTrace? stackTrace,
        }) {
          sentryMessages.add(message);
        },
        supabaseSink: (_) {},
        sentryEnabled: true,
        authenticated: false,
      );

      ErrorReporter.instance.handleAuthStateErrorForTesting(
        const AuthException('Invalid Refresh Token: Already Used'),
        StackTrace.empty,
      );

      expect(sentryMessages, <String>['Supabase auth state error']);
    });
  });

  group('Sentry beforeSend session dedupe and cap (MY-WEB-APP-4)', () {
    tearDown(() {
      ErrorReporter.instance.resetForTesting();
    });

    SentryEvent buildExceptionEvent({
      required String type,
      required String value,
      required String fileName,
      required String function,
      required int lineNo,
      required int colNo,
    }) {
      return SentryEvent(
        exceptions: [
          SentryException(
            type: type,
            value: value,
            stackTrace: SentryStackTrace(
              frames: [
                SentryStackFrame(
                  fileName: 'lib/app_root.dart',
                  function: 'runFrame',
                  lineNo: 10,
                  colNo: 1,
                ),
                SentryStackFrame(
                  fileName: fileName,
                  function: function,
                  lineNo: lineNo,
                  colNo: colNo,
                ),
              ],
            ),
          ),
        ],
      );
    }

    test('configures beforeSend while keeping sendDefaultPii disabled', () {
      final options = SentryFlutterOptions();
      ErrorReporter.instance.configureSentryForTesting(options);
      expect(options.beforeSend, isNotNull);
      expect(options.sendDefaultPii, isFalse);
    });

    test('deduplicates repeated CanvasKit null-check events per session', () {
      final hint = Hint();
      SentryEvent? first;
      var dropped = 0;

      for (var i = 0; i < 20; i++) {
        final event = buildExceptionEvent(
          type: 'NoSuchMethodError',
          value: 'Null check operator used on a null value',
          fileName: 'main.dart.js',
          function: 'hm1.a',
          lineNo: 117119,
          colNo: 33,
        );
        final res = ErrorReporter.instance.beforeSendSentryEvent(event, hint);
        if (i == 0) {
          first = res;
        } else if (res == null) {
          dropped++;
        }
      }

      expect(first, isNotNull);
      expect(dropped, 19);
      final snap = ErrorReporter.instance.diagnosticSnapshot();
      expect(snap.sentryReportedCount, 1);
      expect(snap.suppressedSentryDuplicateCount, 19);
      expect(snap.suppressedSentryThrottleCount, 0);
    });

    test('allows distinct exception locations while capping session at 10', () {
      final hint = Hint();

      final e1 = buildExceptionEvent(
        type: 'NoSuchMethodError',
        value: 'Null check operator used on a null value',
        fileName: 'surface.dart',
        function: 'Surface.rasterizeToCanvas',
        lineNo: 132,
        colNo: 20,
      );
      final e2 = buildExceptionEvent(
        type: 'NoSuchMethodError',
        value: 'Null check operator used on a null value',
        fileName: 'other_widget.dart',
        function: 'OtherWidget.build',
        lineNo: 42,
        colNo: 5,
      );

      expect(ErrorReporter.instance.beforeSendSentryEvent(e1, hint), isNotNull);
      expect(ErrorReporter.instance.beforeSendSentryEvent(e2, hint), isNotNull);
      var snap = ErrorReporter.instance.diagnosticSnapshot();
      expect(snap.sentryReportedCount, 2);
      expect(snap.suppressedSentryDuplicateCount, 0);

      for (var i = 0; i < 11; i++) {
        final distinct = SentryEvent(
          message: SentryMessage('Synthetic distinct failure #$i'),
        );
        ErrorReporter.instance.beforeSendSentryEvent(distinct, hint);
      }

      snap = ErrorReporter.instance.diagnosticSnapshot();
      expect(snap.sentryReportedCount, 10);
      expect(snap.suppressedSentryThrottleCount, 3);
    });

    test('sanitizes PII emails inside exception values before deduplicating',
        () {
      final hint = Hint();
      final e1 = buildExceptionEvent(
        type: 'StateError',
        value: 'Sync failed for alice@example.com',
        fileName: 'sync_service.dart',
        function: 'sync',
        lineNo: 88,
        colNo: 12,
      );
      final e2 = buildExceptionEvent(
        type: 'StateError',
        value: 'Sync failed for bob@example.org',
        fileName: 'sync_service.dart',
        function: 'sync',
        lineNo: 88,
        colNo: 12,
      );

      expect(ErrorReporter.instance.beforeSendSentryEvent(e1, hint), isNotNull);
      expect(ErrorReporter.instance.beforeSendSentryEvent(e2, hint), isNull);
      final snap = ErrorReporter.instance.diagnosticSnapshot();
      expect(snap.sentryReportedCount, 1);
      expect(snap.suppressedSentryDuplicateCount, 1);
    });
  });

  group('Flutter web WebGL context lost (MY-WEB-APP-8 / MY-WEB-APP-T)', () {
    tearDown(() {
      ErrorReporter.instance.resetForTesting();
    });

    test('ignores CanvasKit transferToImageBitmap InvalidStateError', () {
      const message =
          "InvalidStateError: Failed to execute 'transferToImageBitmap' "
          "on 'OffscreenCanvas': WebGL context lost";
      expect(
        ErrorReporter.instance
            .isIgnorableFlutterWebGlContextLostErrorForTesting(message),
        isTrue,
      );
    });

    test('does not ignore unrelated InvalidStateError from app code', () {
      const message = 'InvalidStateError: stream already listened to';
      expect(
        ErrorReporter.instance
            .isIgnorableFlutterWebGlContextLostErrorForTesting(message),
        isFalse,
      );
    });

    test('beforeSend drops the uncaught JS event (handled: no)', () {
      final event = SentryEvent(
        exceptions: [
          SentryException(
            type: 'InvalidStateError',
            value: "Failed to execute 'transferToImageBitmap' on "
                "'OffscreenCanvas'",
          ),
        ],
      );
      expect(
        ErrorReporter.instance.beforeSendSentryEvent(event, Hint()),
        isNull,
      );
      expect(
        ErrorReporter.instance.diagnosticSnapshot().sentryReportedCount,
        0,
      );
    });
  });
}
