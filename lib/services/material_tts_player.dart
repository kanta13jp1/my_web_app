import 'material_tts_player_stub.dart'
    if (dart.library.js_interop) 'material_tts_player_web.dart' as platform;

/// Platform playback backend for material TTS (Issue #6935).
///
/// The web implementation plays server-generated audio through an
/// `HTMLAudioElement` and falls back to the browser's built-in
/// `speechSynthesis`, mirroring `AiUniversityVoicePage`. Non-web
/// platforms use the stub, whose playback calls throw [UnsupportedError]
/// so the service surfaces its error state instead of failing silently.
abstract interface class MaterialTtsPlayer {
  /// Whether this platform can play TTS audio at all.
  bool get isSupported;

  /// Plays the audio at [dataUrl] and completes when playback ends.
  Future<void> playAudioDataUrl(String dataUrl);

  /// Speaks [text] with the browser's built-in speech synthesis and
  /// completes when the utterance ends.
  Future<void> speakWithWebSpeech(String text);

  /// Stops any in-progress playback immediately.
  void stop();
}

/// Creates the platform [MaterialTtsPlayer].
MaterialTtsPlayer createMaterialTtsPlayer() =>
    platform.createMaterialTtsPlayer();
