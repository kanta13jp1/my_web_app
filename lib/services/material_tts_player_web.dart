import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'material_tts_player.dart';

/// Web implementation backed by `HTMLAudioElement` + `speechSynthesis`,
/// the same stack `AiUniversityVoicePage` already uses for its quiz
/// question TTS.
class WebMaterialTtsPlayer implements MaterialTtsPlayer {
  web.HTMLAudioElement? _audio;
  Completer<void>? _audioCompleter;
  Completer<void>? _speechCompleter;

  @override
  bool get isSupported => true;

  @override
  Future<void> playAudioDataUrl(String dataUrl) async {
    _stopAudio();
    final audio = web.HTMLAudioElement();
    _audio = audio;
    final completer = Completer<void>();
    _audioCompleter = completer;
    audio.addEventListener(
      'ended',
      ((web.Event _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS,
    );
    audio.addEventListener(
      'error',
      ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(StateError('TTS audio playback failed'));
        }
      }).toJS,
    );
    audio.src = dataUrl;
    audio.play();
    await completer.future;
  }

  @override
  Future<void> speakWithWebSpeech(String text) async {
    final completer = Completer<void>();
    _speechCompleter = completer;
    final utter = web.SpeechSynthesisUtterance(text);
    utter.lang = 'ja-JP';
    utter.rate = 1.0;
    utter.onend = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    utter.onerror = ((web.Event _) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('Web Speech synthesis failed'));
      }
    }).toJS;
    web.window.speechSynthesis.speak(utter);
    await completer.future;
  }

  @override
  void stop() {
    _stopAudio();
    web.window.speechSynthesis.cancel();
    final completer = _speechCompleter;
    _speechCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  void _stopAudio() {
    final audio = _audio;
    _audio = null;
    if (audio != null) {
      audio.pause();
    }
    final completer = _audioCompleter;
    _audioCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }
}

/// Creates the web player.
MaterialTtsPlayer createMaterialTtsPlayer() => WebMaterialTtsPlayer();
