import 'voice_stt_recorder_stub.dart'
    if (dart.library.js_interop) 'voice_stt_recorder_web.dart' as platform;

/// Platform speech-capture backend for voice-answer STT (Issue #6936).
///
/// The web implementation records the microphone with `MediaRecorder`
/// (the same stack as the voice-clone consent recorder) and, in
/// parallel, collects the browser's built-in `SpeechRecognition`
/// transcript as a fallback. Non-web platforms use the stub, whose
/// capture calls throw [UnsupportedError] so the service surfaces its
/// error state instead of failing silently.
abstract interface class VoiceSttRecorder {
  /// Whether this platform can capture speech at all.
  bool get isSupported;

  /// Starts microphone capture. Throws when the microphone is
  /// unavailable or permission is denied.
  Future<void> startRecording();

  /// Stops capture and returns the recorded audio as base64
  /// (`audio/webm`), ready to send to the `ai-hub` `voice.stt` action.
  Future<String> stopRecordingToBase64();

  /// Transcript the browser's built-in speech recognition collected
  /// during the last recording, or an empty string when it captured
  /// nothing (unsupported browser, no speech, recognition error).
  String get lastWebSpeechTranscript;

  /// Aborts any in-progress capture immediately.
  void cancel();
}

/// Creates the platform [VoiceSttRecorder].
VoiceSttRecorder createVoiceSttRecorder() => platform.createVoiceSttRecorder();
