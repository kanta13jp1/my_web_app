import 'voice_stt_recorder.dart';

/// Non-web stub: voice-answer STT capture is only available in the web
/// build, where the browser provides the microphone and speech engines.
class StubVoiceSttRecorder implements VoiceSttRecorder {
  @override
  bool get isSupported => false;

  @override
  Future<void> startRecording() =>
      throw UnsupportedError('Microphone capture is web-only');

  @override
  Future<String> stopRecordingToBase64() =>
      throw UnsupportedError('Microphone capture is web-only');

  @override
  String get lastWebSpeechTranscript => '';

  @override
  void cancel() {}
}

/// Creates the non-web stub recorder.
VoiceSttRecorder createVoiceSttRecorder() => StubVoiceSttRecorder();
