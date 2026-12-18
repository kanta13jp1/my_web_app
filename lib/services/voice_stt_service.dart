import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'voice_stt_recorder.dart';

/// Transcription state of [VoiceSttService].
enum VoiceSttStatus { idle, recording, transcribing, error }

/// Sends one recorded utterance to the server STT. Returns the decoded
/// `ai-hub` response map, or null when the server has no transcript
/// for the utterance (the caller then falls back to Web Speech).
typedef VoiceSttServerFetch = Future<Map<String, dynamic>?> Function(
  String audioBase64,
);

/// Speech-to-text for AI University voice answers (Issue #6936).
///
/// This reuses the existing voice-learning stack: the learner's speech
/// is recorded with `MediaRecorder` and sent to the Supabase Edge
/// Function `ai-hub` action `voice.stt`, which transcribes it with
/// Deepgram Nova-2 and returns `{success: true, transcript: ...}`.
/// While recording, the browser's built-in `SpeechRecognition`
/// collects a transcript in parallel, and when the server path is
/// unavailable (for example `DEEPGRAM_API_KEY` not configured, a
/// function error, or an empty server transcript) that Web Speech
/// transcript is used instead — the mirror image of the `voice.tts` /
/// Web Speech fallback the material TTS service (#6935) uses. The
/// page then hands the transcript to the existing `quiz.evaluate`
/// flow, so the learner receives evaluation feedback for exactly the
/// words that were transcribed.
class VoiceSttService {
  VoiceSttService({
    VoiceSttRecorder? recorder,
    VoiceSttServerFetch? serverFetch,
  })  : _recorder = recorder ?? createVoiceSttRecorder(),
        _serverFetch = serverFetch ?? _fetchServerStt;

  final VoiceSttRecorder _recorder;
  final VoiceSttServerFetch _serverFetch;

  /// Current transcription state; the UI listens to this.
  final ValueNotifier<VoiceSttStatus> status =
      ValueNotifier<VoiceSttStatus>(VoiceSttStatus.idle);

  /// Latest transcript produced by [stopAndTranscribe].
  final ValueNotifier<String> transcript = ValueNotifier<String>('');

  int _generation = 0;

  /// Whether recording or transcription is in progress.
  bool get isActive =>
      status.value == VoiceSttStatus.recording ||
      status.value == VoiceSttStatus.transcribing;

  static Future<Map<String, dynamic>?> _fetchServerStt(
    String audioBase64,
  ) async {
    final resp = await Supabase.instance.client.functions.invoke(
      'ai-hub',
      body: {
        'action': 'voice.stt',
        'audio_base64': audioBase64,
        'language': 'ja',
      },
    );
    final data = resp.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return null;
  }

  /// Starts capturing the learner's speech.
  ///
  /// On failure (microphone denied, unsupported platform) the status
  /// becomes [VoiceSttStatus.error] and the learner can fall back to
  /// text input.
  Future<void> startRecording() async {
    if (status.value == VoiceSttStatus.recording) return;
    final generation = ++_generation;
    transcript.value = '';
    try {
      await _recorder.startRecording();
    } catch (_) {
      if (generation == _generation) {
        status.value = VoiceSttStatus.error;
      }
      return;
    }
    if (generation == _generation) {
      status.value = VoiceSttStatus.recording;
    }
  }

  /// Stops capturing and transcribes the utterance.
  ///
  /// Returns the transcript, or null when neither the server STT nor
  /// the Web Speech fallback produced one (the status then becomes
  /// [VoiceSttStatus.error]).
  Future<String?> stopAndTranscribe() async {
    if (status.value != VoiceSttStatus.recording) return null;
    final generation = _generation;
    status.value = VoiceSttStatus.transcribing;
    String audioBase64;
    try {
      audioBase64 = await _recorder.stopRecordingToBase64();
    } catch (_) {
      if (generation == _generation) {
        status.value = VoiceSttStatus.error;
      }
      return null;
    }
    if (generation != _generation) return null;
    Map<String, dynamic>? data;
    if (audioBase64.isNotEmpty) {
      try {
        data = await _serverFetch(audioBase64);
      } catch (_) {
        // Server STT unreachable (offline, not signed in, function
        // error): fall through to the Web Speech fallback below.
        data = null;
      }
    }
    if (generation != _generation) return null;
    final serverTranscript = data?['transcript']?.toString().trim() ?? '';
    final resolved = serverTranscript.isNotEmpty
        ? serverTranscript
        : _recorder.lastWebSpeechTranscript.trim();
    if (resolved.isEmpty) {
      status.value = VoiceSttStatus.error;
      return null;
    }
    transcript.value = resolved;
    status.value = VoiceSttStatus.idle;
    return resolved;
  }

  /// Aborts capture/transcription and returns the state to idle.
  void cancel() {
    _generation++;
    _recorder.cancel();
    if (status.value != VoiceSttStatus.idle) {
      status.value = VoiceSttStatus.idle;
    }
  }

  /// Cancels capture and releases the notifiers.
  void dispose() {
    cancel();
    status.dispose();
    transcript.dispose();
  }
}
