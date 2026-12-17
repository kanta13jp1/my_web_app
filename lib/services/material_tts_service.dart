import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'material_tts_player.dart';
import 'material_tts_text.dart';

/// Playback state of [MaterialTtsService].
enum MaterialTtsStatus { idle, loading, playing, error }

/// Fetches one chunk of server-generated TTS audio. Returns the decoded
/// `ai-hub` response map, or null when the server has no audio for the
/// chunk (the caller then falls back to Web Speech).
typedef MaterialTtsServerFetch = Future<Map<String, dynamic>?> Function(
  String text,
);

/// Text-to-speech for AI University material (Issue #6935).
///
/// This reuses the existing voice-learning stack: the Supabase Edge
/// Function `ai-hub` action `voice.tts` returns base64 audio that is
/// played through an HTMLAudioElement, and when the server reports the
/// `webspeech` fallback (for example ElevenLabs unavailable) — or the
/// request itself fails — the browser's built-in Web Speech API speaks
/// the text instead. That is exactly the flow `AiUniversityVoicePage`
/// already uses for its quiz question; this service generalises it from
/// a 200-character quiz excerpt to a full material body by cleaning the
/// Markdown and playing it back chunk by chunk.
class MaterialTtsService {
  MaterialTtsService({
    MaterialTtsPlayer? player,
    MaterialTtsServerFetch? serverFetch,
  })  : _player = player ?? createMaterialTtsPlayer(),
        _serverFetch = serverFetch ?? _fetchServerTts;

  final MaterialTtsPlayer _player;
  final MaterialTtsServerFetch _serverFetch;

  /// Current playback state; the UI listens to this.
  final ValueNotifier<MaterialTtsStatus> status =
      ValueNotifier<MaterialTtsStatus>(MaterialTtsStatus.idle);

  int _generation = 0;

  /// Whether playback is being prepared or is in progress.
  bool get isActive =>
      status.value == MaterialTtsStatus.loading ||
      status.value == MaterialTtsStatus.playing;

  static Future<Map<String, dynamic>?> _fetchServerTts(String text) async {
    final resp = await Supabase.instance.client.functions.invoke(
      'ai-hub',
      body: {'action': 'voice.tts', 'text': text},
    );
    final data = resp.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return null;
  }

  /// Speaks the material [title] plus its Markdown [body] from the top.
  Future<void> speakMaterial({
    required String title,
    required String body,
  }) async {
    await speakPlainText(materialTtsSpeechText(title: title, body: body));
  }

  /// Speaks already-prepared plain [text], chunk by chunk.
  Future<void> speakPlainText(String text) async {
    final chunks = materialTtsChunks(text);
    if (chunks.isEmpty) return;
    stop();
    final generation = ++_generation;
    status.value = MaterialTtsStatus.loading;
    try {
      for (final chunk in chunks) {
        if (generation != _generation) return;
        await _speakChunk(chunk, generation);
        if (generation != _generation) return;
      }
      if (generation == _generation) {
        status.value = MaterialTtsStatus.idle;
      }
    } catch (_) {
      if (generation == _generation) {
        status.value = MaterialTtsStatus.error;
      }
    }
  }

  Future<void> _speakChunk(String chunk, int generation) async {
    Map<String, dynamic>? data;
    try {
      data = await _serverFetch(chunk);
    } catch (_) {
      // Server TTS unreachable (offline, not signed in, function error):
      // fall through to the Web Speech fallback below.
      data = null;
    }
    if (generation != _generation) return;
    final base64Audio = data?['audio_base64']?.toString() ?? '';
    final fallback = data?['fallback']?.toString() ?? '';
    status.value = MaterialTtsStatus.playing;
    if (base64Audio.isNotEmpty && fallback != 'webspeech') {
      await _player.playAudioDataUrl('data:audio/mpeg;base64,$base64Audio');
      return;
    }
    // Server TTS unavailable for this chunk: browser built-in speech,
    // the same fallback the existing voice-learning page uses.
    await _player.speakWithWebSpeech(chunk);
  }

  /// Stops playback and returns the state to idle.
  void stop() {
    _generation++;
    _player.stop();
    if (status.value != MaterialTtsStatus.idle) {
      status.value = MaterialTtsStatus.idle;
    }
  }

  /// Stops playback and releases the status notifier.
  void dispose() {
    stop();
    status.dispose();
  }
}
