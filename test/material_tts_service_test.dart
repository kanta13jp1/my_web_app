import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/material_tts_player.dart';
import 'package:my_web_app/services/material_tts_service.dart';

/// Playback-routing contract for Issue #6935 (material TTS).
///
/// The tests use a fake player and a fake server fetch, so they assert
/// the user-visible behaviour — server audio is played when the server
/// returns it, and the browser speech fallback speaks the text when it
/// does not — with no network, Supabase instance or browser involved.
class _FakePlayer implements MaterialTtsPlayer {
  final List<String> playedDataUrls = [];
  final List<String> spokenTexts = [];
  int stopCalls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<void> playAudioDataUrl(String dataUrl) async {
    playedDataUrls.add(dataUrl);
  }

  @override
  Future<void> speakWithWebSpeech(String text) async {
    spokenTexts.add(text);
  }

  @override
  void stop() {
    stopCalls++;
  }
}

void main() {
  test('plays server-generated audio when ai-hub returns audio_base64',
      () async {
    final player = _FakePlayer();
    final service = MaterialTtsService(
      player: player,
      serverFetch: (_) async => {'audio_base64': 'QUJD', 'fallback': ''},
    );

    await service.speakPlainText('教材の本文です。');

    expect(player.playedDataUrls, ['data:audio/mpeg;base64,QUJD']);
    expect(player.spokenTexts, isEmpty);
    expect(service.status.value, MaterialTtsStatus.idle);
    service.dispose();
  });

  test('falls back to Web Speech when the server reports webspeech', () async {
    final player = _FakePlayer();
    final service = MaterialTtsService(
      player: player,
      serverFetch: (_) async => {'audio_base64': '', 'fallback': 'webspeech'},
    );

    await service.speakPlainText('教材の本文です。');

    expect(player.playedDataUrls, isEmpty);
    expect(player.spokenTexts, ['教材の本文です。']);
    expect(service.status.value, MaterialTtsStatus.idle);
    service.dispose();
  });

  test('falls back to Web Speech when the server request throws', () async {
    final player = _FakePlayer();
    final service = MaterialTtsService(
      player: player,
      serverFetch: (_) async => throw StateError('offline'),
    );

    await service.speakPlainText('教材の本文です。');

    expect(player.playedDataUrls, isEmpty);
    expect(player.spokenTexts, ['教材の本文です。']);
    expect(service.status.value, MaterialTtsStatus.idle);
    service.dispose();
  });

  test('stop during playback returns the status to idle', () async {
    final player = _FakePlayer();
    final service = MaterialTtsService(
      player: player,
      serverFetch: (_) async => {'audio_base64': 'QUJD'},
    );

    final playing = service.speakPlainText('教材の本文です。');
    service.stop();
    await playing;

    expect(player.stopCalls, greaterThanOrEqualTo(1));
    expect(service.status.value, MaterialTtsStatus.idle);
    service.dispose();
  });
}
