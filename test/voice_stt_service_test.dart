import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/voice_stt_recorder.dart';
import 'package:my_web_app/services/voice_stt_service.dart';

/// Transcription-routing contract for Issue #6936 (voice-answer STT).
///
/// The tests use a fake recorder and a fake server fetch, so they
/// assert the user-visible behaviour — the server transcript is used
/// when `ai-hub` returns one, and the Web Speech transcript collected
/// during the recording is used when it does not — with no network,
/// Supabase instance, microphone or browser involved.
class _FakeRecorder implements VoiceSttRecorder {
  String base64ToReturn = 'QUJD';
  String webSpeechTranscript = '';
  int startCalls = 0;
  int cancelCalls = 0;
  bool startThrows = false;

  @override
  bool get isSupported => true;

  @override
  Future<void> startRecording() async {
    startCalls++;
    if (startThrows) throw StateError('mic denied');
  }

  @override
  Future<String> stopRecordingToBase64() async => base64ToReturn;

  @override
  String get lastWebSpeechTranscript => webSpeechTranscript;

  @override
  void cancel() {
    cancelCalls++;
  }
}

void main() {
  test('uses the server transcript when ai-hub voice.stt returns one',
      () async {
    final recorder = _FakeRecorder();
    String? sentBase64;
    final service = VoiceSttService(
      recorder: recorder,
      serverFetch: (audioBase64) async {
        sentBase64 = audioBase64;
        return {'success': true, 'transcript': 'これはテストの回答です。'};
      },
    );

    await service.startRecording();
    expect(service.status.value, VoiceSttStatus.recording);
    final transcript = await service.stopAndTranscribe();

    expect(sentBase64, 'QUJD');
    expect(transcript, 'これはテストの回答です。');
    expect(service.transcript.value, 'これはテストの回答です。');
    expect(service.status.value, VoiceSttStatus.idle);
    service.dispose();
  });

  test('falls back to Web Speech when the server request throws', () async {
    final recorder = _FakeRecorder()..webSpeechTranscript = 'ブラウザ認識の回答';
    final service = VoiceSttService(
      recorder: recorder,
      serverFetch: (_) async => throw StateError('offline'),
    );

    await service.startRecording();
    final transcript = await service.stopAndTranscribe();

    expect(transcript, 'ブラウザ認識の回答');
    expect(service.status.value, VoiceSttStatus.idle);
    service.dispose();
  });

  test('falls back to Web Speech when the server transcript is empty',
      () async {
    final recorder = _FakeRecorder()..webSpeechTranscript = 'ブラウザ認識の回答';
    final service = VoiceSttService(
      recorder: recorder,
      serverFetch: (_) async => {'success': true, 'transcript': ''},
    );

    await service.startRecording();
    final transcript = await service.stopAndTranscribe();

    expect(transcript, 'ブラウザ認識の回答');
    expect(service.status.value, VoiceSttStatus.idle);
    service.dispose();
  });

  test('reports an error when neither path produces a transcript', () async {
    final recorder = _FakeRecorder();
    final service = VoiceSttService(
      recorder: recorder,
      serverFetch: (_) async => {'error': 'DEEPGRAM_API_KEY not configured'},
    );

    await service.startRecording();
    final transcript = await service.stopAndTranscribe();

    expect(transcript, isNull);
    expect(service.status.value, VoiceSttStatus.error);
    service.dispose();
  });

  test('reports an error when the microphone cannot start', () async {
    final recorder = _FakeRecorder()..startThrows = true;
    final service = VoiceSttService(
      recorder: recorder,
      serverFetch: (_) async => {'transcript': 'unused'},
    );

    await service.startRecording();

    expect(service.status.value, VoiceSttStatus.error);
    service.dispose();
  });
}
