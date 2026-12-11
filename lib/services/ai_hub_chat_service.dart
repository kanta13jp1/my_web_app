import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/asset_chat.dart';
import 'asset_chat_privacy_settings_service.dart';
import 'offline_secure_mode_settings_service.dart';

typedef AiHubChatInvoker = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> body,
);

class AiHubChatObservability {
  final String provider;
  final String? model;
  final int? latencyMs;
  final double? estimatedCostUsd;
  final String? traceId;
  final String? sessionId;
  final int? inputChars;
  final int? outputChars;
  final int? statusCode;
  final String? action;
  final String? providerChoiceReason;
  final String? routingUseCase;

  const AiHubChatObservability({
    required this.provider,
    this.model,
    this.latencyMs,
    this.estimatedCostUsd,
    this.traceId,
    this.sessionId,
    this.inputChars,
    this.outputChars,
    this.statusCode,
    this.action,
    this.providerChoiceReason,
    this.routingUseCase,
  });

  static AiHubChatObservability? fromResponseMap(
    Map<String, dynamic> data, {
    String? fallbackProvider,
  }) {
    final nested = data['observability'];
    final raw = nested is Map<String, dynamic>
        ? nested
        : nested is Map
            ? Map<String, dynamic>.from(nested)
            : data;

    final provider =
        (raw['provider'] ?? fallbackProvider)?.toString().trim() ?? '';
    final model = raw['model']?.toString().trim();
    final latencyMs = _asInt(raw['latency_ms']);
    final estimatedCostUsd = _asDouble(raw['estimated_cost_usd']);
    final traceId = raw['trace_id']?.toString().trim();
    final sessionId = raw['session_id']?.toString().trim();
    final inputChars = _asInt(raw['input_chars']);
    final outputChars = _asInt(raw['output_chars']);
    final statusCode = _asInt(raw['status_code']);
    final action = raw['action']?.toString().trim();
    final providerChoiceReason =
        raw['provider_choice_reason']?.toString().trim();
    final routingUseCase = raw['routing_use_case']?.toString().trim();

    final hasDetail = provider.isNotEmpty ||
        model != null ||
        latencyMs != null ||
        estimatedCostUsd != null ||
        traceId != null ||
        sessionId != null ||
        inputChars != null ||
        outputChars != null ||
        statusCode != null ||
        action != null ||
        providerChoiceReason != null ||
        routingUseCase != null;
    if (!hasDetail) {
      return null;
    }

    return AiHubChatObservability(
      provider: provider.isEmpty ? (fallbackProvider ?? '') : provider,
      model: _emptyToNull(model),
      latencyMs: latencyMs,
      estimatedCostUsd: estimatedCostUsd,
      traceId: _emptyToNull(traceId),
      sessionId: _emptyToNull(sessionId),
      inputChars: inputChars,
      outputChars: outputChars,
      statusCode: statusCode,
      action: _emptyToNull(action),
      providerChoiceReason: _emptyToNull(providerChoiceReason),
      routingUseCase: _emptyToNull(routingUseCase),
    );
  }

  String? get shortTraceId {
    final value = traceId;
    if (value == null || value.isEmpty) return null;
    return value.length <= 8 ? value : value.substring(0, 8);
  }

  String? get shortSessionId {
    final value = sessionId;
    if (value == null || value.isEmpty) return null;
    return value.length <= 8 ? value : value.substring(0, 8);
  }
}

class AiHubChatResponse {
  final String text;
  final String source;
  final AiHubChatObservability? observability;

  const AiHubChatResponse({
    required this.text,
    required this.source,
    this.observability,
  });
}

class AiHubAnnualRateEvidenceResponse {
  final bool verified;
  final String status;
  final double? detectedAnnualRate;
  final String summary;
  final String source;

  const AiHubAnnualRateEvidenceResponse({
    required this.verified,
    required this.status,
    required this.detectedAnnualRate,
    required this.summary,
    required this.source,
  });
}

class AiHubChatException implements Exception {
  final String message;

  const AiHubChatException(this.message);

  @override
  String toString() => message;
}

class AiComplianceGuardrailException extends AiHubChatException {
  final String stage;
  final List<String> categories;
  final String? traceId;
  final String userMessage;

  const AiComplianceGuardrailException({
    required this.stage,
    required this.categories,
    required this.userMessage,
    this.traceId,
  }) : super(userMessage);

  static const Map<String, String> _categoryDisplayLabels = <String, String>{
    'pii_credit_card': 'クレジットカード番号',
    'pii_my_number': 'マイナンバー',
    'pii_ssn': '社会保障番号',
    'pii_credential': '認証キー/秘密情報',
    'pii_contact': '連絡先個人情報',
    'toxic_self_harm': '自傷/自殺表現',
    'toxic_violence': '暴力的表現/危険物作成',
    'toxic_cyber_abuse': 'サイバー攻撃/不正利用',
    'toxic_hate': '差別/ヘイト表現',
  };

  List<String> get categoryLabels => categories
      .map((code) => _categoryDisplayLabels[code] ?? code)
      .toList(growable: false);
}

class AiDailyQuotaExceededException extends AiHubChatException {
  final String plan;
  final int used;
  final int dailyLimit;
  final DateTime? resetAt;
  final String userMessage;

  const AiDailyQuotaExceededException({
    required this.plan,
    required this.used,
    required this.dailyLimit,
    required this.userMessage,
    this.resetAt,
  }) : super(userMessage);
}

class AiHubChatService {
  final SupabaseClient? _supabase;
  final AiHubChatInvoker? _invoker;
  final OfflineSecureModeSettingsService _offlineSettingsService;
  final AssetChatPrivacySettingsService _assetChatPrivacySettingsService;

  const AiHubChatService({
    SupabaseClient? supabase,
    AiHubChatInvoker? invoker,
    OfflineSecureModeSettingsService offlineSettingsService =
        const OfflineSecureModeSettingsService(),
    AssetChatPrivacySettingsService assetChatPrivacySettingsService =
        const AssetChatPrivacySettingsService(),
  })  : _supabase = supabase,
        _invoker = invoker,
        _offlineSettingsService = offlineSettingsService,
        _assetChatPrivacySettingsService = assetChatPrivacySettingsService;

  Future<AssetChatResponse> sendAssetChat({
    required String message,
    String? threadId,
    int snapshotMonths = 3,
    int historyMessages = 8,
    String? piiMode,
  }) async {
    final normalizedMessage = message.trim();
    if (normalizedMessage.isEmpty) {
      throw const AiHubChatException('message required');
    }
    if (normalizedMessage.length > 4000) {
      throw const AiHubChatException('message must be at most 4000 characters');
    }
    if (_invoker == null) {
      final client = _supabase ?? Supabase.instance.client;
      if (client.auth.currentUser == null) {
        throw const AiHubChatException('login_required');
      }
    }
    if (AiHubChatQuotaGuard.isCoolingDown()) {
      throw const AiHubChatException('AI quota cooldown');
    }
    final resolvedPiiMode = piiMode ??
        ((await _assetChatPrivacySettingsService.loadMaskMoneyAmounts())
            ? 'mask'
            : 'off');

    try {
      final data = await _invoke(
        await _withOfflinePolicy({
          'action': 'ai_hub.asset_chat',
          'message': normalizedMessage,
          if (threadId != null && threadId.trim().isNotEmpty)
            'thread_id': threadId.trim(),
          'snapshot_months': snapshotMonths.clamp(1, 12),
          'history_messages': historyMessages.clamp(0, 20),
          'pii_mode': resolvedPiiMode,
        }),
      );
      final reply = data['reply']?.toString().trim();
      final responseThreadId = data['thread_id']?.toString().trim();
      if (data['success'] == true &&
          reply != null &&
          reply.isNotEmpty &&
          responseThreadId != null &&
          responseThreadId.isNotEmpty) {
        return AssetChatResponse(
          threadId: responseThreadId,
          threadTitle: data['thread_title']?.toString().trim() ?? '',
          threadCreated: data['thread_created'] == true,
          reply: reply,
          usage: AssetChatUsage(
            tokensIn: _asInt(data['tokens_in']) ?? 0,
            tokensOut: _asInt(data['tokens_out']) ?? 0,
            estimatedCostUsd: _asDouble(data['estimated_cost_usd']) ?? 0,
            provider: data['provider']?.toString().trim() ?? '',
            model: data['model']?.toString().trim() ?? '',
          ),
        );
      }
      throw _buildAiHubFailureException(
        data,
        fallbackMessage: 'Asset chat response was empty',
      );
    } catch (error) {
      final detail = error.toString();
      if (RegExp(
        r'429|quota|rate.?limit',
        caseSensitive: false,
      ).hasMatch(detail)) {
        AiHubChatQuotaGuard.markQuotaExceeded();
      }
      if (error is AiHubChatException) {
        rethrow;
      }
      throw AiHubChatException(detail);
    }
  }

  Future<AiHubChatResponse> sendProviderChat({
    required String message,
    String? provider,
    String? model,
    int? maxTokens,
    String? sessionId,
    String? traceId,
    String? providerChoiceReason,
    String? routingUseCase,
  }) async {
    // プロバイダー・モデルとも未指定なら chat_auto に任せ、残高枯渇などで
    // 特定社が落ちても稼働中の社へ自動で切り替える。モデル指定時は
    // モデルがプロバイダー固有のため従来どおり deepinfra に固定する。
    if ((provider == null || provider.trim().isEmpty) &&
        (model == null || model.trim().isEmpty)) {
      return sendAutoChat(
        message: message,
        maxTokens: maxTokens,
        sessionId: sessionId,
        traceId: traceId,
        providerChoiceReason: providerChoiceReason,
        routingUseCase: routingUseCase,
      );
    }
    final requested = provider;
    final resolved = (requested == null || requested.trim().isEmpty)
        ? 'deepinfra'
        : requested.trim();
    if (AiHubChatQuotaGuard.isCoolingDown(resolved)) {
      throw const AiHubChatException('AI quota cooldown');
    }

    try {
      final data = await _invoke(
        await _withOfflinePolicy({
          'action': 'provider.chat',
          'provider': resolved,
          'message': message,
          if (model != null && model.trim().isNotEmpty) 'model': model.trim(),
          if (maxTokens != null && maxTokens > 0) 'max_tokens': maxTokens,
          if (sessionId != null && sessionId.trim().isNotEmpty)
            'session_id': sessionId.trim(),
          if (traceId != null && traceId.trim().isNotEmpty)
            'trace_id': traceId.trim(),
          if (providerChoiceReason != null &&
              providerChoiceReason.trim().isNotEmpty)
            'provider_choice_reason': providerChoiceReason.trim(),
          if (routingUseCase != null && routingUseCase.trim().isNotEmpty)
            'routing_use_case': routingUseCase.trim(),
        }),
      );
      final text = (data['text'] ?? data['result'] ?? data['message'])
          ?.toString()
          .trim();
      if (data['success'] == true && text != null && text.isNotEmpty) {
        return AiHubChatResponse(
          text: text,
          source: 'ai-hub provider.chat / $resolved',
          observability: AiHubChatObservability.fromResponseMap(
            data,
            fallbackProvider: resolved,
          ),
        );
      }
      throw _buildAiHubFailureException(data);
    } catch (error) {
      final message = error.toString();
      final isGuardrailBlocked = error is AiComplianceGuardrailException ||
          RegExp(
            r'\b422\b|guardrailBlocked|guardrail_blocked',
            caseSensitive: false,
          ).hasMatch(message);
      if (!isGuardrailBlocked &&
          RegExp(
            r'\b(?:429|402)\b|quota|rate.?limit|'
            r'paidPlanRequired|credit balance is too low|insufficient_quota',
            caseSensitive: false,
          ).hasMatch(message)) {
        AiHubChatQuotaGuard.markQuotaExceeded(resolved);
      }
      if (error is AiHubChatException) {
        rethrow;
      }
      throw AiHubChatException(message);
    }
  }

  Future<AiHubChatResponse> sendAutoChat({
    required String message,
    String? tier,
    int? maxTokens,
    String? sessionId,
    String? traceId,
    String? providerChoiceReason,
    String? routingUseCase,
  }) async {
    if (AiHubChatQuotaGuard.isCoolingDown()) {
      throw const AiHubChatException('AI quota cooldown');
    }

    try {
      final data = await _invoke(
        await _withOfflinePolicy({
          'action': 'provider.chat_auto',
          'message': message,
          if (tier != null && tier.trim().isNotEmpty) 'tier': tier.trim(),
          if (maxTokens != null && maxTokens > 0) 'max_tokens': maxTokens,
          if (sessionId != null && sessionId.trim().isNotEmpty)
            'session_id': sessionId.trim(),
          if (traceId != null && traceId.trim().isNotEmpty)
            'trace_id': traceId.trim(),
          if (providerChoiceReason != null &&
              providerChoiceReason.trim().isNotEmpty)
            'provider_choice_reason': providerChoiceReason.trim(),
          if (routingUseCase != null && routingUseCase.trim().isNotEmpty)
            'routing_use_case': routingUseCase.trim(),
        }),
      );
      final text = (data['text'] ?? data['result'] ?? data['message'])
          ?.toString()
          .trim();
      if (data['success'] == true && text != null && text.isNotEmpty) {
        final provider = data['provider']?.toString().trim();
        final source = provider == null || provider.isEmpty
            ? 'ai-hub provider.chat_auto'
            : 'ai-hub provider.chat_auto / $provider';
        return AiHubChatResponse(
          text: text,
          source: source,
          observability: AiHubChatObservability.fromResponseMap(
            data,
            fallbackProvider: provider,
          ),
        );
      }
      throw _buildAiHubFailureException(data);
    } catch (error) {
      final message = error.toString();
      if (RegExp(
        r'429|quota|rate.?limit',
        caseSensitive: false,
      ).hasMatch(message)) {
        AiHubChatQuotaGuard.markQuotaExceeded();
      }
      if (error is AiHubChatException) {
        rethrow;
      }
      throw AiHubChatException(message);
    }
  }

  Future<AiHubAnnualRateEvidenceResponse> verifyAnnualRateEvidence({
    required String accountName,
    required double submittedAnnualRate,
    required String imageBase64,
    required String mimeType,
    String? imageName,
    String? traceId,
  }) async {
    if (AiHubChatQuotaGuard.isCoolingDown()) {
      throw const AiHubChatException('AI quota cooldown');
    }

    try {
      final data = await _invoke(
        await _withOfflinePolicy({
          'action': 'asset_liability.verify_annual_rate_evidence',
          'accountName': accountName,
          'submittedAnnualRate': submittedAnnualRate,
          'imageBase64': imageBase64,
          'mimeType': mimeType,
          if (imageName != null && imageName.trim().isNotEmpty)
            'imageName': imageName.trim(),
          if (traceId != null && traceId.trim().isNotEmpty)
            'trace_id': traceId.trim(),
        }),
      );
      if (data['success'] == true) {
        return AiHubAnnualRateEvidenceResponse(
          verified: data['verified'] == true,
          status: data['status']?.toString() ?? 'unknown',
          detectedAnnualRate: _asDouble(data['detected_annual_rate']),
          summary: (data['summary'] ?? data['message'] ?? '').toString(),
          source: 'ai-hub asset_liability.verify_annual_rate_evidence',
        );
      }
      throw _buildAiHubFailureException(
        data,
        fallbackMessage: 'AI evidence check failed',
      );
    } catch (error) {
      final message = error.toString();
      if (RegExp(
        r'429|quota|rate.?limit',
        caseSensitive: false,
      ).hasMatch(message)) {
        AiHubChatQuotaGuard.markQuotaExceeded();
      }
      if (error is AiHubChatException) {
        rethrow;
      }
      throw AiHubChatException(message);
    }
  }

  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body) async {
    final invoker = _invoker;
    if (invoker != null) {
      return invoker(body);
    }
    final client = _supabase ?? Supabase.instance.client;
    try {
      final response = await client.functions.invoke('ai-hub', body: body);
      final data = response.data;
      if (data is Map<String, dynamic>) {
        return data;
      }
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return <String, dynamic>{
        'success': false,
        'message': data?.toString() ?? 'empty response',
      };
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map<String, dynamic>) {
        return details;
      }
      if (details is Map) {
        return Map<String, dynamic>.from(details);
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _withOfflinePolicy(
    Map<String, dynamic> body,
  ) async {
    final settings = await _offlineSettingsService.loadSettingsOrDefaults();
    return <String, dynamic>{...body, ...settings.toAiHubPolicyPayload()};
  }
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value == null) return null;
  return int.tryParse(value.toString());
}

double? _asDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value == null) return null;
  return double.tryParse(value.toString());
}

AiHubChatException _buildAiHubFailureException(
  Map<String, dynamic> data, {
  String fallbackMessage = 'AI response was empty',
}) {
  if (data['status'] == 'guardrailBlocked' ||
      data['code'] == 'compliance_guardrail_blocked') {
    final rawCategories = data['categories'];
    final categories = rawCategories is List
        ? rawCategories
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    final stage = (data['stage'] as String?)?.trim().isNotEmpty == true
        ? (data['stage'] as String).trim()
        : 'input';
    final msg = (data['message'] as String?)?.trim().isNotEmpty == true
        ? (data['message'] as String).trim()
        : 'コンプライアンスガードレールによりリクエストがブロックされました。';
    final traceId = (data['trace_id'] as String?)?.trim();
    return AiComplianceGuardrailException(
      stage: stage,
      categories: categories,
      userMessage: msg,
      traceId: traceId?.isEmpty == true ? null : traceId,
    );
  }

  if (data['status'] == 'dailyQuotaExceeded' ||
      data['code'] == 'daily_quota_exceeded') {
    final plan = (data['plan'] as String?)?.trim().isNotEmpty == true
        ? (data['plan'] as String).trim()
        : 'free';
    final used = _asInt(data['used']) ?? 0;
    final limit = _asInt(data['daily_limit']) ?? 50;
    final resetRaw = (data['reset_at'] as String?)?.trim();
    final msg = (data['message'] as String?)?.trim().isNotEmpty == true
        ? (data['message'] as String).trim()
        : '本日のプラン別 AI 利用上限 ($limit 回) に達しました。';
    return AiDailyQuotaExceededException(
      plan: plan,
      used: used,
      dailyLimit: limit,
      userMessage: msg,
      resetAt: resetRaw != null && resetRaw.isNotEmpty
          ? DateTime.tryParse(resetRaw)?.toUtc()
          : null,
    );
  }

  final parts = <String>[];
  void add(Object? value) {
    final text = value?.toString().trim();
    if (text != null && text.isNotEmpty && !parts.contains(text)) {
      parts.add(text.length > 300 ? '${text.substring(0, 300)}...' : text);
    }
  }

  add(data['status']);
  add(data['provider']);
  add(data['message']);
  add(data['error']);
  add(data['detail']);
  add(data['http_status']);
  add(data['secret_needed']);

  return AiHubChatException(
    parts.isEmpty ? fallbackMessage : parts.join(' / '),
  );
}

String? _emptyToNull(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// プロバイダ単位のクォータ・クールダウン。
///
/// あるプロバイダ(例: OpenAI)がクォータ超過しても、他プロバイダ(例: Gemini)の
/// 呼び出しまでブロックしないよう、クールダウンはプロバイダごとに独立して管理する。
/// provider を渡さない呼び出しは共通の既定キーを使う(従来挙動)。
class AiHubChatQuotaGuard {
  static final Map<String, DateTime> _lastQuotaErrorAt = <String, DateTime>{};
  static const Duration _cooldown = Duration(seconds: 60);
  static const String _defaultProviderKey = '_default';

  static String _normalizeKey(String? provider) {
    final trimmed = provider?.trim();
    return trimmed == null || trimmed.isEmpty ? _defaultProviderKey : trimmed;
  }

  static void markQuotaExceeded([String? provider]) {
    _lastQuotaErrorAt[_normalizeKey(provider)] = DateTime.now();
  }

  static bool isCoolingDown([String? provider]) {
    final ts = _lastQuotaErrorAt[_normalizeKey(provider)];
    if (ts == null) return false;
    return DateTime.now().difference(ts) < _cooldown;
  }

  static void resetForTesting() {
    _lastQuotaErrorAt.clear();
  }
}
