import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'voice_stt_recorder.dart';

/// Creates the web recorder.
VoiceSttRecorder createVoiceSttRecorder() => WebVoiceSttRecorder();

/// Web implementation backed by `MediaRecorder` + `SpeechRecognition`,
/// the same stack the voice-clone consent recorder uses for capture
/// and the Cartesia voice client uses for browser speech recognition.
///
/// The recorder captures the microphone audio for the server-side
/// `ai-hub` `voice.stt` action (Deepgram) while, in parallel, the
/// browser's built-in speech recognition collects a transcript that
/// the service can fall back to when the server path is unavailable.
class WebVoiceSttRecorder implements VoiceSttRecorder {
  web.MediaRecorder? _recorder;
  web.MediaStream? _stream;
  final List<JSObject> _chunks = <JSObject>[];
  Completer<void>? _stopCompleter;
  String _selectedMime = 'audio/webm';

  web.SpeechRecognition? _recognition;
  final StringBuffer _webSpeechBuffer = StringBuffer();
  Timer? _recognitionResumeTimer;
  bool _capturing = false;
  bool _webSpeechDisabled = false;

  @override
  bool get isSupported => true;

  @override
  String get lastWebSpeechTranscript => _webSpeechBuffer.toString().trim();

  @override
  Future<void> startRecording() async {
    cancel();
    _chunks.clear();
    _webSpeechBuffer.clear();
    _webSpeechDisabled = false;

    final mediaDevices = web.window.navigator.mediaDevices;
    final constraints = web.MediaStreamConstraints(audio: true.toJS);
    final stream = await mediaDevices.getUserMedia(constraints).toDart;
    _stream = stream;

    String mime = 'audio/webm;codecs=opus';
    if (!web.MediaRecorder.isTypeSupported(mime)) {
      mime = 'audio/webm';
      if (!web.MediaRecorder.isTypeSupported(mime)) {
        mime = 'audio/mp4';
        if (!web.MediaRecorder.isTypeSupported(mime)) {
          mime = '';
        }
      }
    }
    _selectedMime = mime.isEmpty ? 'audio/webm' : mime.split(';').first;

    final options = mime.isNotEmpty
        ? web.MediaRecorderOptions(mimeType: mime)
        : web.MediaRecorderOptions();
    final recorder = web.MediaRecorder(stream, options);
    _recorder = recorder;

    recorder.addEventListener(
      'dataavailable',
      (final web.Event event) {
        final blobEvent = event as web.BlobEvent;
        final data = blobEvent.data;
        if (data.size > 0) {
          _chunks.add(data as JSObject);
        }
      }.toJS,
    );

    final completer = Completer<void>();
    _stopCompleter = completer;
    recorder.addEventListener(
      'stop',
      (final web.Event _) {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }.toJS,
    );

    _capturing = true;
    recorder.start(250);
    _startWebSpeechRecognition();
  }

  @override
  Future<String> stopRecordingToBase64() async {
    final recorder = _recorder;
    if (recorder == null) {
      throw StateError('No active recording session');
    }
    _capturing = false;
    _stopWebSpeechRecognition();

    final completer = _stopCompleter;
    if (recorder.state != 'inactive') {
      recorder.stop();
    } else if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    if (completer != null) {
      await completer.future.timeout(const Duration(seconds: 5));
    }

    final blob = web.Blob(
      _chunks.toJS,
      web.BlobPropertyBag(type: _selectedMime),
    );
    final arrayBuffer = await blob.arrayBuffer().toDart;
    final Uint8List bytes = arrayBuffer.toDart.asUint8List();
    _recorder = null;
    _stopStreamTracks();
    return base64Encode(bytes);
  }

  @override
  void cancel() {
    _capturing = false;
    _stopWebSpeechRecognition();
    final recorder = _recorder;
    _recorder = null;
    if (recorder != null && recorder.state != 'inactive') {
      recorder.stop();
    }
    _stopStreamTracks();
  }

  void _stopStreamTracks() {
    final stream = _stream;
    _stream = null;
    if (stream != null) {
      for (final track in stream.getTracks().toDart) {
        track.stop();
      }
    }
  }

  void _startWebSpeechRecognition() {
    if (_webSpeechDisabled) return;
    try {
      final recognition = web.SpeechRecognition();
      recognition.lang = 'ja-JP';
      recognition.continuous = true;
      recognition.interimResults = false;
      recognition.maxAlternatives = 1;
      recognition.onresult = ((web.SpeechRecognitionEvent event) {
        final results = event.results;
        if (results.length == 0) return;
        final result = results.item(results.length - 1);
        if (!result.isFinal) return;
        final transcript = result.item(0).transcript.trim();
        if (transcript.isNotEmpty) {
          if (_webSpeechBuffer.isNotEmpty) _webSpeechBuffer.write(' ');
          _webSpeechBuffer.write(transcript);
        }
      }).toJS;
      recognition.onerror = ((web.SpeechRecognitionErrorEvent event) {
        // A denied microphone or an unavailable recognition service
        // cannot recover by restarting; other errors (no-speech,
        // aborted) are routine and leave the server STT path primary.
        if (event.error == 'not-allowed' ||
            event.error == 'service-not-allowed' ||
            event.error == 'audio-capture') {
          _webSpeechDisabled = true;
        }
      }).toJS;
      recognition.onend = (() {
        if (_capturing && !_webSpeechDisabled) {
          _recognitionResumeTimer?.cancel();
          _recognitionResumeTimer = Timer(
            const Duration(milliseconds: 250),
            () {
              if (_capturing) _startWebSpeechRecognition();
            },
          );
        }
      }).toJS;
      _recognition = recognition;
      recognition.start();
    } catch (_) {
      // SpeechRecognition is unsupported in this browser: the fallback
      // transcript simply stays empty.
      _recognition = null;
    }
  }

  void _stopWebSpeechRecognition() {
    _recognitionResumeTimer?.cancel();
    _recognitionResumeTimer = null;
    final recognition = _recognition;
    _recognition = null;
    if (recognition != null) {
      try {
        recognition.stop();
      } catch (_) {
        // Already stopped; nothing to do.
      }
    }
  }
}
