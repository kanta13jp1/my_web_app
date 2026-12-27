// lib/utils/error_reporter.dart
//
// Flutter エラー → Sentry + submit-feedback EF への自動報告
//
// 仕組み:
//   1. FlutterError.onError   … Flutterフレームワークエラー
//   2. PlatformDispatcher.onError … 未捕捉 Dart ランタイムエラー
//   3. AppLogger.error 経由  … 明示的に記録されたエラー
//   4. SENTRY_DSN dart-define … 本番Sentryプロジェクトへ送信
//
// 保護策:
//   - ログイン済みユーザーのみ送信
//   - セッション内で同一エラー（先頭120文字）は重複送信しない
//   - セッション内の最大送信数: 10件
//   - 報告中の再帰ループを防ぐフラグ

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:my_web_app/services/auth_callback_url.dart';

typedef SentryCaptureCallback = FutureOr<void> Function(
  String message, {
  Object? error,
  StackTrace? stackTrace,
});

typedef SupabaseTelemetryCallback = FutureOr<void> Function(
  Map<String, Object?> payload,
);

class ErrorReporterDiagnosticSnapshot {
  const ErrorReporterDiagnosticSnapshot({
    required this.sentryEnabled,
    required this.handlersInstalled,
    required this.reportedCount,
    required this.suppressedDuplicateCount,
    required this.suppressedThrottleCount,
    required this.uniqueFingerprints,
    required this.platform,
    this.sentryReportedCount = 0,
    this.suppressedSentryDuplicateCount = 0,
    this.suppressedSentryThrottleCount = 0,
  });

  final bool sentryEnabled;
  final bool handlersInstalled;
  final int reportedCount;
  final int suppressedDuplicateCount;
  final int suppressedThrottleCount;
  final int uniqueFingerprints;
  final String platform;
  final int sentryReportedCount;
  final int suppressedSentryDuplicateCount;
  final int suppressedSentryThrottleCount;
}

class ErrorReporter {
  ErrorReporter._();
  static final ErrorReporter instance = ErrorReporter._();

  static const int _maxPerSession = 10;
  static const int _maxSentryEventsPerSession = 10;
  static const String _sentryDsn = String.fromEnvironment('SENTRY_DSN');
  static const String _sentryEnvironment =
      String.fromEnvironment('SENTRY_ENVIRONMENT');
  static const String _sentryRelease = String.fromEnvironment('SENTRY_RELEASE');
  static const bool _sentryDebug = bool.fromEnvironment('SENTRY_DEBUG');
  static const int _sentryTracesSampleRatePercent = int.fromEnvironment(
    'SENTRY_TRACES_SAMPLE_RATE_PERCENT',
  );

  final Set<String> _seen = {};
  final Set<String> _seenSentryFingerprints = {};
  int _count = 0;
  int _suppressedDuplicateCount = 0;
  int _suppressedThrottleCount = 0;
  int _sentryReportedCount = 0;
  int _suppressedSentryDuplicateCount = 0;
  int _suppressedSentryThrottleCount = 0;
  bool _isReporting = false;
  bool _handlersInstalled = false;
  bool _sentryEnabled = false;
  SentryCaptureCallback? _testSentrySink;
  SupabaseTelemetryCallback? _testSupabaseSink;
  bool _testAuthenticatedOverride = false;

  // ignore: unused_field
  FlutterExceptionHandler? _previousFlutterHandler;
  ErrorCallback? _previousPlatformHandler;
  StreamSubscription<dynamic>? _authSubscription;
  ({Object error, StackTrace stackTrace})? _pendingEmailLinkFailure;

  bool get sentryEnabled => _sentryEnabled;

  ErrorReporterDiagnosticSnapshot diagnosticSnapshot() {
    return ErrorReporterDiagnosticSnapshot(
      sentryEnabled: _sentryEnabled,
      handlersInstalled: _handlersInstalled,
      reportedCount: _count,
      suppressedDuplicateCount: _suppressedDuplicateCount,
      suppressedThrottleCount: _suppressedThrottleCount,
      uniqueFingerprints: _seen.length,
      platform: kIsWeb ? 'web' : 'vm',
      sentryReportedCount: _sentryReportedCount,
      suppressedSentryDuplicateCount: _suppressedSentryDuplicateCount,
      suppressedSentryThrottleCount: _suppressedSentryThrottleCount,
    );
  }

  @visibleForTesting
  void setTestSinks({
    SentryCaptureCallback? sentrySink,
    SupabaseTelemetryCallback? supabaseSink,
    bool sentryEnabled = false,
    bool authenticated = false,
  }) {
    _testSentrySink = sentrySink;
    _testSupabaseSink = supabaseSink;
    _sentryEnabled = sentryEnabled;
    _testAuthenticatedOverride = authenticated;
  }

  @visibleForTesting
  void resetForTesting() {
    _seen.clear();
    _seenSentryFingerprints.clear();
    _count = 0;
    _suppressedDuplicateCount = 0;
    _suppressedThrottleCount = 0;
    _sentryReportedCount = 0;
    _suppressedSentryDuplicateCount = 0;
    _suppressedSentryThrottleCount = 0;
    _isReporting = false;
    _sentryEnabled = false;
    _testSentrySink = null;
    _testSupabaseSink = null;
    _testAuthenticatedOverride = false;
    _pendingEmailLinkFailure = null;
  }

  static String sanitizeMessage(String raw) {
    var sanitized = raw;
    sanitized = sanitized.replaceAll(
      RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
      '[REDACTED_EMAIL]',
    );
    sanitized = sanitized.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9._-]+', caseSensitive: false),
      'Bearer [REDACTED]',
    );
    sanitized = sanitized.replaceAll(
      RegExp(
        r'\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9._-]{8,}(?:\.[A-Za-z0-9._-]+)?',
      ),
      '[REDACTED_JWT]',
    );
    return sanitized;
  }

  static Map<String, Object?> buildTelemetryPayload({
    required String message,
    Object? error,
    StackTrace? stackTrace,
  }) {
    final rawFull = error != null ? '$message: $error' : message;
    final cleanMessage = sanitizeMessage(rawFull);
    final stackLines = stackTrace == null
        ? ''
        : sanitizeMessage(stackTrace.toString().split('\n').take(6).join('\n'));
    final content = '[自動エラー報告]\n'
        '$cleanMessage'
        '${stackLines.isNotEmpty ? '\n\n$stackLines' : ''}';
    return <String, Object?>{
      'action': 'feedback.submit',
      'category': 'bug',
      // 自動エラー報告は公開 GitHub Issue 化せず hub_data 記録のみに留める
      // (core-hub feedback.submit が source を見て Issue 化を抑止)。
      'source': 'auto_error_report',
      'message': content.substring(0, min(2000, content.length)),
    };
  }

  bool get _hasSentryDsn => isValidSentryDsn(_sentryDsn);

  @visibleForTesting
  static SentryUser buildSentryUser(String userId) {
    return SentryUser(id: userId);
  }

  static bool isValidSentryDsn(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.contains(RegExp(r'\s'))) {
      return false;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    if (uri.host.isEmpty || uri.userInfo.isEmpty) return false;
    return uri.pathSegments.any((segment) => segment.isNotEmpty);
  }

  SupabaseClient? get _supabaseOrNull {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// `main()` の Supabase.initialize() 直後に呼ぶ。
  /// SENTRY_DSN が設定されていれば、Sentry の zone 内で appRunner を実行する。
  Future<void> install({
    required FutureOr<void> Function() appRunner,
  }) async {
    if (_handlersInstalled) {
      await appRunner();
      return;
    }

    var appRunnerStarted = false;
    Future<void> guardedAppRunner() async {
      appRunnerStarted = true;
      _sentryEnabled = true;
      _watchAuthChanges();
      _syncSentryUser();
      _installFlutterHandlers();
      await appRunner();
    }

    if (_hasSentryDsn) {
      try {
        await SentryFlutter.init(
          _configureSentry,
          appRunner: guardedAppRunner,
        );
        return;
      } catch (error) {
        _sentryEnabled = false;
        debugPrint('Sentry initialization failed: $error');
      }
    }

    if (!appRunnerStarted) {
      _installFlutterHandlers();
      await appRunner();
    }
  }

  @visibleForTesting
  void configureSentryForTesting(SentryFlutterOptions options) =>
      _configureSentry(options);

  @visibleForTesting
  static String buildSentryEventFingerprint(SentryEvent event) {
    final exceptions = event.exceptions;
    if (exceptions != null && exceptions.isNotEmpty) {
      final primary = exceptions.last;
      final type = primary.type?.trim() ?? '';
      final rawValue = primary.value ?? event.throwable?.toString() ?? '';
      final cleanValue = sanitizeMessage(rawValue);
      final clippedValue = cleanValue.substring(0, min(120, cleanValue.length));

      SentryStackFrame? topFrame;
      for (final ex in exceptions.reversed) {
        final frames = ex.stackTrace?.frames;
        if (frames != null && frames.isNotEmpty) {
          topFrame = frames.last;
          break;
        }
      }

      final frameSig = topFrame == null
          ? ''
          : '${topFrame.fileName ?? topFrame.absPath ?? ''}:'
              '${topFrame.function ?? ''}:'
              '${topFrame.lineNo ?? ''}:'
              '${topFrame.colNo ?? ''}';
      return 'exc|$type|$clippedValue|$frameSig';
    }

    final throwable = event.throwable;
    if (throwable != null) {
      final clean = sanitizeMessage(throwable.toString());
      final clipped = clean.substring(0, min(120, clean.length));
      return 'throwable|${throwable.runtimeType}|$clipped';
    }

    final formatted = event.message?.formatted;
    if (formatted != null && formatted.isNotEmpty) {
      final clean = sanitizeMessage(formatted);
      final clipped = clean.substring(0, min(120, clean.length));
      return 'msg|$clipped';
    }

    return 'unknown|${event.transaction ?? ''}|${event.culprit ?? ''}';
  }

  @visibleForTesting
  SentryEvent? beforeSendSentryEvent(SentryEvent event, Hint hint) {
    if (isIgnorableSentryEventForTesting(event)) {
      _suppressedSentryDuplicateCount++;
      return null;
    }
    final fingerprint = buildSentryEventFingerprint(event);
    if (_seenSentryFingerprints.contains(fingerprint)) {
      _suppressedSentryDuplicateCount++;
      return null;
    }
    if (_sentryReportedCount >= _maxSentryEventsPerSession) {
      _suppressedSentryThrottleCount++;
      return null;
    }
    _seenSentryFingerprints.add(fingerprint);
    _sentryReportedCount++;
    return event;
  }

  void _configureSentry(SentryFlutterOptions options) {
    final environment = _sentryEnvironment.trim().isNotEmpty
        ? _sentryEnvironment.trim()
        : (kReleaseMode ? 'production' : 'development');
    final tracesSampleRatePercent =
        _sentryTracesSampleRatePercent.clamp(0, 100).toDouble();

    options
      ..dsn = _sentryDsn.trim()
      ..environment = environment
      ..debug = _sentryDebug
      ..sendDefaultPii = false
      ..beforeSend = beforeSendSentryEvent;

    if (_sentryRelease.trim().isNotEmpty) {
      options.release = _sentryRelease.trim();
    }
    if (tracesSampleRatePercent > 0) {
      options.tracesSampleRate = tracesSampleRatePercent / 100;
    }
  }

  void _installFlutterHandlers() {
    if (_handlersInstalled) return;
    _handlersInstalled = true;

    _previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (isIgnorableWebGlTexStorageError(details.exceptionAsString())) {
        return;
      }
      if (_isIgnorableFlutterWebGlContextLostError(
        details.exceptionAsString(),
      )) {
        return;
      }
      if (_isIgnorableFlutterWebFocusTraversalLayoutError(
        details.exceptionAsString(),
        details.stack,
      )) {
        return;
      }
      if (_isIgnorableFlutterWebInkHoverError(
        details.exceptionAsString(),
        details.stack,
        details: details,
      )) {
        return;
      }
      _syncSentryUser();
      _previousFlutterHandler?.call(details);
      report(
        details.exceptionAsString(),
        stackTrace: details.stack,
        captureSentry: false,
      );
    };

    _previousPlatformHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      if (isIgnorableWebGlTexStorageError(error.toString())) {
        return true;
      }
      if (_isIgnorableFlutterWebGlContextLostError(error.toString())) {
        return true;
      }
      if (_isIgnorableFlutterWebFocusTraversalLayoutError(
        error.toString(),
        stack,
      )) {
        return true;
      }
      if (_isIgnorableFlutterWebInkHoverError(error.toString(), stack)) {
        return true;
      }
      _syncSentryUser();
      _previousPlatformHandler?.call(error, stack);
      report(
        error.toString(),
        error: error,
        stackTrace: stack,
        captureSentry: _previousPlatformHandler == null,
      );
      return false; // 既存のクラッシュハンドラを妨げない
    };
  }

  // Old Mobile Safari (15.x) lacks WebGL2 texStorage2D used by CanvasKit,
  // producing a fatal NoSuchMethodError on first frame. It is a browser
  // capability limit, not an app defect, so do not report it as fatal.
  @visibleForTesting
  static bool isIgnorableWebGlTexStorageError(String message) {
    return message.contains('texStorage2D');
  }

  bool _isIgnorableFlutterWebInkHoverError(
    String message,
    StackTrace? stackTrace, {
    FlutterErrorDetails? details,
    bool? isWebOverride,
  }) {
    if (!(isWebOverride ?? kIsWeb)) return false;
    if (!message.contains('Null check operator used on a null value')) {
      return false;
    }

    final stack = stackTrace?.toString() ?? '';
    final context = details?.context?.toDescription() ?? '';
    final library = details?.library ?? '';

    // Flutter Web can dispatch a delayed hover/focus callback to an
    // InkResponse after its Element has already been unmounted. In release,
    // dart2js minifies the same framework path; keep the signatures narrow.
    final hasReleaseInkStack = (stack.contains('.auU') &&
            stack.contains('.uT') &&
            stack.contains('.cgd')) ||
        (stack.contains('.avQ') &&
            stack.contains('.v_') &&
            stack.contains('.chZ')) ||
        (stack.contains('.gO') &&
            stack.contains('.gnc') &&
            stack.contains('.ge2') &&
            stack.contains('.aEM') &&
            stack.contains('.aTV') &&
            stack.contains('.asE')) ||
        // Release 1.0.2730 (2026-12-19, /blog/post): the scheduler-delivered
        // events Q/R share the dispatch tail from d1b.$1 onward and differ
        // only in the head frames, so pair the shared tail tokens with
        // each head.
        (stack.contains('.et0') &&
            stack.contains('.c5f') &&
            stack.contains('.bT6') &&
            stack.contains('.d1J') &&
            stack.contains('.aTI') &&
            stack.contains('.bvd')) ||
        (stack.contains('.et0') &&
            stack.contains('.c5f') &&
            stack.contains('.bT6') &&
            stack.contains('.d1J') &&
            stack.contains('.aVg')) ||
        // Release 1.0.2730: event S took the runZonedGuarded route.
        (stack.contains('.iIE') &&
            stack.contains('.bPV') &&
            stack.contains('.cXe') &&
            stack.contains('.iZr') &&
            stack.contains('.j0g'));

    // Older signature sets were only reachable from the widgets library,
    // but the 1.0.2730 Q/R events arrived via the scheduler (library
    // 'scheduler library', context 'thrown during a scheduler callback'),
    // so the signature branch never fired for them. Widen the route gate
    // only in combination with a signature match; a scheduler origin by
    // itself never suppresses an error.
    final hasKnownFrameworkRoute = details == null ||
        library.contains('widgets') ||
        library.contains('scheduler') ||
        context.contains('scheduler callback');

    return stack.contains('_InkResponseState') ||
        stack.contains('InkResponse') ||
        stack.contains('MouseTracker') ||
        context.contains('MouseTracker') ||
        context.contains('mouse') ||
        hasReleaseInkStack && hasKnownFrameworkRoute;
  }

  @visibleForTesting
  bool isIgnorableFlutterWebInkHoverErrorForTesting(
    String message,
    StackTrace? stackTrace, {
    FlutterErrorDetails? details,
  }) {
    return _isIgnorableFlutterWebInkHoverError(
      message,
      stackTrace,
      details: details,
      isWebOverride: true,
    );
  }

  // CanvasKit loses its WebGL context when the browser reclaims the GPU
  // (tab backgrounding, driver reset). The engine then throws
  // InvalidStateError from OffscreenCanvas.transferToImageBitmap. This is
  // engine-internal, not an app bug: it recurs on plain pages with no WebGL
  // or platform-view code (MY-WEB-APP-8 on /blog/post 2026-12-04,
  // MY-WEB-APP-T on /tokushoho 2026-12-23, both fatal / handled: no).
  // Match narrowly on the engine signature so real InvalidStateErrors
  // from app code still report.
  bool _isIgnorableFlutterWebGlContextLostError(
    String message, {
    bool? isWebOverride,
  }) {
    if (!(isWebOverride ?? kIsWeb)) return false;
    final lower = message.toLowerCase();
    final isTransferFailure = lower.contains('transfertoimagebitmap') &&
        lower.contains('invalidstateerror');
    final isContextLost = lower.contains('webgl context lost') ||
        (lower.contains('context lost') && lower.contains('offscreencanvas'));
    return isTransferFailure || isContextLost;
  }

  @visibleForTesting
  bool isIgnorableFlutterWebGlContextLostErrorForTesting(String message) {
    return _isIgnorableFlutterWebGlContextLostError(
      message,
      isWebOverride: true,
    );
  }

  // Sentry captures uncaught JS errors (handled: no) before the Flutter
  // handlers above see them, so the same signature must drop in beforeSend.
  @visibleForTesting
  bool isIgnorableSentryEventForTesting(SentryEvent event) {
    final parts = <String>[
      event.message?.formatted ?? '',
      event.throwable?.toString() ?? '',
      for (final ex in event.exceptions ?? const <SentryException>[])
        '${ex.type ?? ''} ${ex.value ?? ''}',
    ];
    return _isIgnorableFlutterWebGlContextLostError(
      parts.join(' '),
      isWebOverride: true,
    );
  }

  @visibleForTesting
  bool isIgnorableFlutterWebFocusTraversalLayoutErrorForTesting(
    String message,
    StackTrace? stackTrace,
  ) {
    return _isIgnorableFlutterWebFocusTraversalLayoutError(
      message,
      stackTrace,
      isWebOverride: true,
    );
  }

  // Flutter Web can trigger focus traversal before every candidate RenderBox
  // has completed layout. The framework path is minified in release builds, so
  // match the traversal shape instead of one exact symbol suffix.
  bool _isIgnorableFlutterWebFocusTraversalLayoutError(
    String message,
    StackTrace? stackTrace, {
    bool? isWebOverride,
  }) {
    if (!(isWebOverride ?? kIsWeb)) return false;
    if (!message.contains('RenderBox was not laid out')) return false;

    final stack = stackTrace?.toString() ?? '';
    final hasDebugFocusTraversalStack =
        stack.contains('FocusTraversalPolicy') ||
            stack.contains('FocusTraversalGroup');
    final hasReleaseFocusTraversalStackV1 = stack.contains('.gN') &&
        stack.contains('.gn') &&
        stack.contains('.ge') &&
        stack.contains('Object.e') &&
        stack.contains('Object.dy') &&
        stack.contains('.ak');
    final hasReleaseFocusTraversalStackV2 = stack.contains('.gn') &&
        stack.contains('.ge') &&
        stack.contains('Object.e') &&
        stack.contains('Object.d') &&
        (stack.contains('.aF') || stack.contains('.aG')) &&
        (stack.contains('.aU') || stack.contains('.aV')) &&
        stack.contains('.at');

    return hasDebugFocusTraversalStack ||
        hasReleaseFocusTraversalStackV1 ||
        hasReleaseFocusTraversalStackV2;
  }

  /// AppLogger.error から呼ばれる (caught errors)
  void report(
    String message, {
    Object? error,
    StackTrace? stackTrace,
    bool captureSentry = true,
  }) {
    if (_isReporting) return;
    _isReporting = true;
    try {
      _scheduleReport(
        message,
        error: error,
        stackTrace: stackTrace,
        captureSentry: captureSentry,
      );
    } finally {
      _isReporting = false;
    }
  }

  void _scheduleReport(
    String message, {
    Object? error,
    StackTrace? stackTrace,
    bool captureSentry = true,
  }) {
    // エラーフィンガープリント（最初の120文字）
    final rawFull = error != null ? '$message: $error' : message;
    final fullMessage = sanitizeMessage(rawFull);
    final fingerprint = fullMessage.substring(0, min(120, fullMessage.length));
    if (_seen.contains(fingerprint)) {
      _suppressedDuplicateCount++;
      return;
    }
    _seen.add(fingerprint);

    if (captureSentry) {
      _captureSentryException(
        fullMessage,
        error: error,
        stackTrace: stackTrace,
      );
    }

    final payload = buildTelemetryPayload(
      message: message,
      error: error,
      stackTrace: stackTrace,
    );

    if (_testSupabaseSink != null) {
      if (!_testAuthenticatedOverride) return;
      if (_count >= _maxPerSession) {
        _suppressedThrottleCount++;
        return;
      }
      _count++;
      try {
        _testSupabaseSink!(payload);
      } catch (_) {
        // 報告失敗は無視（無限ループ防止）
      }
      return;
    }

    // ログイン確認
    final supabase = _supabaseOrNull;
    if (supabase == null) return;

    final user = supabase.auth.currentUser;
    if (user == null) return;

    // スロットリング
    if (_count >= _maxPerSession) {
      _suppressedThrottleCount++;
      return;
    }
    _count++;

    // 非同期で静かに送信
    Future.microtask(() async {
      try {
        await supabase.functions.invoke(
          'core-hub',
          body: payload,
        );
      } catch (_) {
        // 報告失敗は無視（無限ループ防止）
      }
    });
  }

  void _captureSentryException(
    String message, {
    Object? error,
    StackTrace? stackTrace,
    SentryLevel? level,
    List<String>? fingerprint,
  }) {
    if (!_sentryEnabled) return;

    if (_testSentrySink != null) {
      try {
        _testSentrySink!(
          message,
          error: error,
          stackTrace: stackTrace,
        );
      } catch (_) {
        // 報告失敗は無視
      }
      return;
    }

    _syncSentryUser();
    unawaited(
      Sentry.captureException(
        error ?? message,
        stackTrace: stackTrace,
        withScope: (scope) async {
          await scope.setTag('error_reporter.source', 'app_logger');
          await scope.setContexts('error_reporter', {'message': message});
          if (level != null) {
            scope.level = level;
          }
          if (fingerprint != null) {
            scope.fingerprint = fingerprint;
          }
        },
      ),
    );
  }

  /// `#token_hash=` のメールのリンクでログインできなかった。
  ///
  /// `main` は描画前 (Sentry の初期化前) にリンクを確かめるので、
  /// まだ送れないときは 1 件だけ預かり、Sentry が使えるようになったら送る。
  /// 利用環境 (期限切れのリンク、電波) で起きるので warning として、
  /// リンクの種類ごとに別の issue に数える。
  void reportEmailLinkSignInFailure(Object error, StackTrace stackTrace) {
    if (!_sentryEnabled) {
      _pendingEmailLinkFailure ??= (error: error, stackTrace: stackTrace);
      return;
    }
    _captureSentryException(
      'Supabase auth: email link sign-in failed',
      error: error,
      stackTrace: stackTrace,
      level: SentryLevel.warning,
      fingerprint: const ['supabase-auth-email-token-hash-failed'],
    );
  }

  void _flushPendingEmailLinkFailure() {
    final pending = _pendingEmailLinkFailure;
    if (pending == null || !_sentryEnabled) return;
    _pendingEmailLinkFailure = null;
    reportEmailLinkSignInFailure(pending.error, pending.stackTrace);
  }

  @visibleForTesting
  void flushPendingEmailLinkFailureForTesting() =>
      _flushPendingEmailLinkFailure();

  void _watchAuthChanges() {
    _flushPendingEmailLinkFailure();
    final supabase = _supabaseOrNull;
    if (supabase == null) return;

    _authSubscription ??= supabase.auth.onAuthStateChange.listen(
      (_) {
        _syncSentryUser();
      },
      onError: _handleAuthStateError,
    );
  }

  /// onAuthStateChange は最後のエラーを後から購読した listener にも再送する
  /// (BehaviorSubject)。onError が無いと Sentry の zone で未処理の fatal に
  /// なるため、ここで受け止める (MY-WEB-APP-D)。
  void _handleAuthStateError(Object error, StackTrace stackTrace) {
    final hasSession = _supabaseOrNull?.auth.currentSession != null;
    if (AuthCallbackUrl.isStaleCallbackError(error, hasSession: hasSession)) {
      return;
    }
    if (AuthCallbackUrl.isMissingVerifierError(error)) {
      // 未ログインで verifier が無い = メールのリンクを別のブラウザで開いた。
      // アプリの不具合ではなく利用環境で起きるので、画面で案内したうえで
      // warning として別の issue に数える (MY-WEB-APP-D を再発に見せない)。
      _captureSentryException(
        'Supabase auth: sign-in link opened in another browser',
        error: error,
        stackTrace: stackTrace,
        level: SentryLevel.warning,
        fingerprint: const ['supabase-auth-link-opened-in-other-browser'],
      );
      return;
    }
    _captureSentryException(
      'Supabase auth state error',
      error: error,
      stackTrace: stackTrace,
    );
  }

  @visibleForTesting
  void handleAuthStateErrorForTesting(Object error, StackTrace stackTrace) =>
      _handleAuthStateError(error, stackTrace);

  void _syncSentryUser() {
    if (!_sentryEnabled) return;

    final supabase = _supabaseOrNull;
    final user = supabase?.auth.currentUser;
    unawaited(
      Future<void>.sync(
        () => Sentry.configureScope((scope) async {
          await scope.setTag(
            'supabase.auth',
            user == null ? 'anonymous' : 'authenticated',
          );
          if (user == null) {
            await scope.setUser(null);
            return;
          }
          await scope.setUser(buildSentryUser(user.id));
        }),
      ),
    );
  }
}
