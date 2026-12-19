import 'package:flutter/material.dart';

import '../services/voice_stt_service.dart';

/// Record/transcribe button for AI University voice answers
/// (Issue #6936: 発話の文字起こしとフィードバック).
///
/// Tapping it starts capturing the learner's speech through
/// [VoiceSttService]; tapping again stops the capture, transcribes the
/// utterance via the `ai-hub` `voice.stt` action (with the browser's
/// Web Speech recognition as fallback), and hands the transcript to
/// [onTranscript]. The page then runs the transcript through the
/// existing `quiz.evaluate` flow so the learner receives feedback.
/// The button label follows the service status so the learner can see
/// whether speech is being recorded, transcribed, or failed.
class VoiceSttButton extends StatefulWidget {
  const VoiceSttButton({
    super.key,
    required this.onTranscript,
    this.service,
  });

  /// Called with the transcribed utterance when transcription succeeds.
  final ValueChanged<String> onTranscript;

  /// Transcription service. Injectable for tests; when omitted the
  /// widget creates and owns a real [VoiceSttService].
  final VoiceSttService? service;

  @override
  State<VoiceSttButton> createState() => _VoiceSttButtonState();
}

class _VoiceSttButtonState extends State<VoiceSttButton> {
  late final VoiceSttService _service;
  late final bool _ownsService;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service = widget.service ?? VoiceSttService();
    _service.status.addListener(_onStatusChanged);
  }

  void _onStatusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _service.status.removeListener(_onStatusChanged);
    _service.cancel();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    switch (_service.status.value) {
      case VoiceSttStatus.recording:
        final transcript = await _service.stopAndTranscribe();
        if (!mounted) return;
        if (transcript != null && transcript.isNotEmpty) {
          widget.onTranscript(transcript);
        }
      case VoiceSttStatus.transcribing:
        _service.cancel();
      case VoiceSttStatus.idle:
      case VoiceSttStatus.error:
        await _service.startRecording();
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _service.status.value;
    final colorScheme = Theme.of(context).colorScheme;
    final (String label, IconData icon) = switch (status) {
      VoiceSttStatus.recording => ('録音中...（タップで文字起こし）', Icons.stop),
      VoiceSttStatus.transcribing => ('文字起こし中...（タップで中止）', Icons.mic),
      VoiceSttStatus.error => ('音声認識エラー（タップで再試行）', Icons.mic),
      VoiceSttStatus.idle => ('話して回答', Icons.mic),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _toggle,
            icon: status == VoiceSttStatus.transcribing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(icon),
            label: Text(label),
          ),
        ),
        if (status == VoiceSttStatus.error) ...[
          const SizedBox(height: 6),
          Text(
            '音声を文字起こしできませんでした。もう一度話すか、テキスト入力をご利用ください。',
            style: TextStyle(
              color: colorScheme.error,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }
}
