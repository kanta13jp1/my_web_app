import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/site_guide_catalog_item.dart';
import 'package:my_web_app/pages/site_guide_chat_page.dart';
import 'package:my_web_app/services/ai_hub_chat_service.dart';
import 'package:my_web_app/services/site_guide_chat_service.dart';
import 'package:my_web_app/services/voice_stt_recorder.dart';
import 'package:my_web_app/services/voice_stt_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSiteGuideChatService extends SiteGuideChatService {
  _FakeSiteGuideChatService(this._answer);

  final SiteGuideChatAnswer _answer;
  String? lastQuestion;
  String? lastSessionId;

  @override
  Future<SiteGuideChatAnswer> answerQuestion(
    String question, {
    String? sessionId,
  }) async {
    lastQuestion = question;
    lastSessionId = sessionId;
    return _answer;
  }
}

class _NoopVoiceSttRecorder implements VoiceSttRecorder {
  @override
  bool get isSupported => true;

  @override
  Future<void> startRecording() async {}

  @override
  Future<String> stopRecordingToBase64() async => '';

  @override
  String get lastWebSpeechTranscript => '';

  @override
  void cancel() {}
}

class _FakeVoiceSttService extends VoiceSttService {
  _FakeVoiceSttService(this._result)
      : super(
          recorder: _NoopVoiceSttRecorder(),
          serverFetch: (_) async => null,
        );

  final String? _result;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<void> startRecording() async {
    startCalls += 1;
    status.value = VoiceSttStatus.recording;
  }

  @override
  Future<String?> stopAndTranscribe() async {
    stopCalls += 1;
    status.value = VoiceSttStatus.transcribing;
    await Future<void>.delayed(Duration.zero);
    final result = _result;
    if (result == null) {
      status.value = VoiceSttStatus.error;
      return null;
    }
    transcript.value = result;
    status.value = VoiceSttStatus.idle;
    return result;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('SiteGuideChatPage sends questions and shows observability', (
    tester,
  ) async {
    var openedTool = false;
    var openedManual = false;
    final service = _FakeSiteGuideChatService(
      SiteGuideChatAnswer(
        text: '資産管理を開くと、お金まわりを一か所で見られます。',
        source: 'test-source',
        answeredAt: DateTime(2026, 4, 23, 22, 30),
        observability: const AiHubChatObservability(
          provider: 'deepinfra',
          latencyMs: 150,
          traceId: 'trace-12345678',
          sessionId: 'session-87654321',
        ),
        suggestions: const <SiteGuideToolSuggestion>[
          SiteGuideToolSuggestion(
            id: 'asset-management',
            title: '資産管理',
            subtitle: 'お金の入口',
            sectionId: 'office',
            sectionTitle: 'Office',
            score: 12,
          ),
        ],
      ),
    );

    final toolCatalog = <SiteGuideActionEntry>[
      SiteGuideActionEntry(
        item: const SiteGuideCatalogItem(
          id: 'asset-management',
          sectionId: 'office',
          sectionTitle: 'Office',
          title: '資産管理',
          subtitle: 'お金の入口',
          keywords: <String>['資産管理'],
        ),
        onOpen: (_) async {
          openedTool = true;
        },
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: SiteGuideChatPage(
          service: service,
          toolCatalog: toolCatalog,
          onOpenUserManual: () {
            openedManual = true;
          },
          isAuthenticated: () => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '資産管理はどこですか');
    await tester.tap(find.byKey(const Key('site_guide_send')));
    await tester.pumpAndSettle();

    expect(service.lastQuestion, '資産管理はどこですか');
    expect(service.lastSessionId, isNotNull);
    expect(find.text('資産管理を開くと、お金まわりを一か所で見られます。'), findsOneWidget);
    expect(find.text('AI observability'), findsOneWidget);
    expect(find.textContaining('trace '), findsOneWidget);
    expect(
      find.byKey(const Key('site_guide_open_asset-management')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('site_guide_open_asset-management')));
    await tester.pumpAndSettle();
    expect(openedTool, isTrue);

    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pumpAndSettle();
    expect(openedManual, isTrue);
  });

  testWidgets('SiteGuideChatPage sends the initial question automatically', (
    tester,
  ) async {
    final service = _FakeSiteGuideChatService(
      SiteGuideChatAnswer(
        text: 'まずは今日の一手から始めましょう。',
        source: 'test-source',
        answeredAt: DateTime(2026, 4, 23, 22, 31),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SiteGuideChatPage(
          initialQuestion: 'まずは何を使えばよいですか',
          service: service,
          toolCatalog: const <SiteGuideActionEntry>[],
          isAuthenticated: () => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(service.lastQuestion, 'まずは何を使えばよいですか');
    expect(find.text('まずは今日の一手から始めましょう。'), findsOneWidget);
  });

  testWidgets('voice input fills the text field without auto-sending', (
    tester,
  ) async {
    final chatService = _FakeSiteGuideChatService(
      SiteGuideChatAnswer(
        text: 'ログイン設定はアカウント画面にあります。',
        source: 'test-source',
        answeredAt: DateTime(2027, 1, 2),
      ),
    );
    final voiceStt = _FakeVoiceSttService('ログイン設定を教えてください');

    await tester.pumpWidget(
      MaterialApp(
        home: SiteGuideChatPage(
          service: chatService,
          toolCatalog: const <SiteGuideActionEntry>[],
          voiceSttService: voiceStt,
          isAuthenticated: () => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Cartesia'), findsNothing);
    expect(find.byKey(const Key('site_guide_voice_input')), findsOneWidget);
    expect(find.byTooltip('音声入力'), findsOneWidget);

    await tester.tap(find.byKey(const Key('site_guide_voice_input')));
    await tester.pumpAndSettle();

    expect(voiceStt.startCalls, 1);
    expect(voiceStt.status.value, VoiceSttStatus.recording);
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(find.byTooltip('録音を停止'), findsOneWidget);

    await tester.tap(find.byKey(const Key('site_guide_voice_input')));
    await tester.pumpAndSettle();

    expect(voiceStt.stopCalls, 1);
    expect(voiceStt.status.value, VoiceSttStatus.idle);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'ログイン設定を教えてください');
    expect(chatService.lastQuestion, isNull);
    expect(find.text('ログイン設定はアカウント画面にあります。'), findsNothing);
    expect(
      find.byKey(const Key('site_guide_voice_input_error')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    voiceStt.dispose();
  });
}
