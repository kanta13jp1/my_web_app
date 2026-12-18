import 'material_tts_player.dart';

/// Non-web stub: material TTS playback is only available in the web
/// build, where the browser provides the audio and speech engines.
class StubMaterialTtsPlayer implements MaterialTtsPlayer {
  @override
  bool get isSupported => false;

  @override
  Future<void> playAudioDataUrl(String dataUrl) =>
      throw UnsupportedError('TTS audio playback is web-only');

  @override
  Future<void> speakWithWebSpeech(String text) =>
      throw UnsupportedError('Web Speech synthesis is web-only');

  @override
  void stop() {}
}

/// Creates the non-web stub player.
MaterialTtsPlayer createMaterialTtsPlayer() => StubMaterialTtsPlayer();
