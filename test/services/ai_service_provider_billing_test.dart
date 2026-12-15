import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/services/ai_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// ai-hub が上流の残高不足を返したときの MAGI の振る舞い (#6822 後の本番エラー)。
void main() {
  late Map<String, int> callsByProvider;

  SupabaseClient buildClient() {
    final mock = MockClient((http.Request request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final path = request.url.path;
      if (path.endsWith('/ai-assistant')) {
        callsByProvider['gemini'] = (callsByProvider['gemini'] ?? 0) + 1;
        return http.Response(
          jsonEncode({'success': true, 'result': 'Gemini の回答'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      final provider = body['provider']?.toString() ?? 'unknown';
      callsByProvider[provider] = (callsByProvider[provider] ?? 0) + 1;
      return http.Response(
        jsonEncode({
          'success': false,
          'status': 'paidPlanRequired',
          'provider': provider,
          'message': '$provider はプロバイダー側で課金が必要です。',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    return SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      httpClient: mock,
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AIService.resetProviderBillingCooldownForTesting();
    callsByProvider = <String, int>{};
  });

  test('paidPlanRequired payload is classified as provider billing', () {
    final error = AIServiceException.fromFunctionPayload({
      'success': false,
      'status': 'paidPlanRequired',
      'message': 'OpenAI はプロバイダー側で課金が必要です。',
    });

    expect(error.isProviderBillingRequired, isTrue);
    expect(error.isRateLimitError, isFalse);
    expect(error.message, 'OpenAI はプロバイダー側で課金が必要です。');
  });

  test('MAGI answers from Gemini and skips billing-blocked providers next time',
      () async {
    final service = AIService(buildClient());

    final first = await service.generateContent(
      model: 'gemini-2.5-flash',
      prompt: 'テスト',
    );
    expect(first, 'Gemini の回答');
    expect(callsByProvider['openai'], greaterThanOrEqualTo(1));
    expect(callsByProvider['anthropic'], greaterThanOrEqualTo(1));

    final openAiCalls = callsByProvider['openai'];
    final anthropicCalls = callsByProvider['anthropic'];

    final second = await AIService(buildClient()).generateContent(
      model: 'gemini-2.5-flash',
      prompt: 'テスト2',
    );
    expect(second, 'Gemini の回答');
    expect(callsByProvider['openai'], openAiCalls);
    expect(callsByProvider['anthropic'], anthropicCalls);
  });
}
