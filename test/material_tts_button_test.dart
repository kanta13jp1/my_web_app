import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/material_tts_service.dart';
import 'package:my_web_app/widgets/material_tts_button.dart';

/// Button contract for Issue #6935 (material TTS).
///
/// The tests drive the button with a fake service and assert only the
/// user-visible input/output: the label shown in each playback state
/// and the title/body handed to the service when the button is tapped.
class _FakeMaterialTtsService extends MaterialTtsService {
  String? spokenTitle;
  String? spokenBody;
  int stopCalls = 0;

  @override
  Future<void> speakMaterial({
    required String title,
    required String body,
  }) async {
    spokenTitle = title;
    spokenBody = body;
    status.value = MaterialTtsStatus.playing;
  }

  @override
  void stop() {
    stopCalls++;
    status.value = MaterialTtsStatus.idle;
  }
}

Widget _app(_FakeMaterialTtsService service) {
  return MaterialApp(
    home: Scaffold(
      body: MaterialTtsButton(
        title: 'LLMの基礎',
        bodyText: '教材の本文です。',
        service: service,
      ),
    ),
  );
}

void main() {
  testWidgets('shows the listen button in the idle state', (tester) async {
    final service = _FakeMaterialTtsService();
    await tester.pumpWidget(_app(service));

    expect(find.text('音声で聞く'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
  });

  testWidgets('tapping the button speaks the material title and body',
      (tester) async {
    final service = _FakeMaterialTtsService();
    await tester.pumpWidget(_app(service));

    await tester.tap(find.text('音声で聞く'));
    await tester.pump();

    expect(service.spokenTitle, 'LLMの基礎');
    expect(service.spokenBody, '教材の本文です。');
    expect(find.text('再生中...（タップで停止）'), findsOneWidget);
  });

  testWidgets('tapping while playing stops playback', (tester) async {
    final service = _FakeMaterialTtsService();
    await tester.pumpWidget(_app(service));

    await tester.tap(find.text('音声で聞く'));
    await tester.pump();
    await tester.tap(find.text('再生中...（タップで停止）'));
    await tester.pump();

    expect(service.stopCalls, greaterThanOrEqualTo(1));
    expect(find.text('音声で聞く'), findsOneWidget);
  });
}
