import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/voice_stt_service.dart';
import 'package:my_web_app/widgets/voice_stt_button.dart';

/// Button contract for Issue #6936 (voice-answer STT).
///
/// The tests drive the button with a fake service and assert only the
/// user-visible input/output: the label shown in each capture state
/// and the transcript handed to the page when transcription succeeds.
class _FakeVoiceSttService extends VoiceSttService {
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<void> startRecording() async {
    startCalls++;
    status.value = VoiceSttStatus.recording;
  }

  @override
  Future<String?> stopAndTranscribe() async {
    stopCalls++;
    status.value = VoiceSttStatus.idle;
    return 'これはテストの回答です。';
  }
}

Widget _app(_FakeVoiceSttService service, List<String> received) {
  return MaterialApp(
    home: Scaffold(
      body: VoiceSttButton(
        service: service,
        onTranscript: received.add,
      ),
    ),
  );
}

void main() {
  testWidgets('shows the speak-to-answer button in the idle state',
      (tester) async {
    final service = _FakeVoiceSttService();
    await tester.pumpWidget(_app(service, []));

    expect(find.text('話して回答'), findsOneWidget);
    expect(find.byIcon(Icons.mic), findsOneWidget);
  });

  testWidgets('tapping once starts recording and shows the stop label',
      (tester) async {
    final service = _FakeVoiceSttService();
    await tester.pumpWidget(_app(service, []));

    await tester.tap(find.text('話して回答'));
    await tester.pump();

    expect(service.startCalls, 1);
    expect(find.text('録音中...（タップで文字起こし）'), findsOneWidget);
  });

  testWidgets('tapping while recording transcribes and returns the text',
      (tester) async {
    final service = _FakeVoiceSttService();
    final received = <String>[];
    await tester.pumpWidget(_app(service, received));

    await tester.tap(find.text('話して回答'));
    await tester.pump();
    await tester.tap(find.text('録音中...（タップで文字起こし）'));
    await tester.pump();

    expect(service.stopCalls, 1);
    expect(received, ['これはテストの回答です。']);
    expect(find.text('話して回答'), findsOneWidget);
  });
}
