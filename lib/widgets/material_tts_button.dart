import 'package:flutter/material.dart';

import '../services/material_tts_service.dart';

/// Play/stop button that reads one AI University material aloud
/// (Issue #6935: 教材テキストの音声再生).
///
/// Tapping it speaks the material title and body through
/// [MaterialTtsService]; tapping again stops playback. The button label
/// follows the service status so the learner can see whether audio is
/// being generated, is playing, or failed.
class MaterialTtsButton extends StatefulWidget {
  const MaterialTtsButton({
    super.key,
    required this.title,
    required this.bodyText,
    this.service,
  });

  /// Material title, spoken first.
  final String title;

  /// Material body (Markdown), spoken after the title.
  final String bodyText;

  /// Playback service. Injectable for tests; when omitted the widget
  /// creates and owns a real [MaterialTtsService].
  final MaterialTtsService? service;

  @override
  State<MaterialTtsButton> createState() => _MaterialTtsButtonState();
}

class _MaterialTtsButtonState extends State<MaterialTtsButton> {
  late final MaterialTtsService _service;
  late final bool _ownsService;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service = widget.service ?? MaterialTtsService();
    _service.status.addListener(_onStatusChanged);
  }

  void _onStatusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _service.status.removeListener(_onStatusChanged);
    _service.stop();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_service.isActive) {
      _service.stop();
    } else {
      _service.speakMaterial(title: widget.title, body: widget.bodyText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _service.status.value;
    final colorScheme = Theme.of(context).colorScheme;
    final (String label, IconData icon) = switch (status) {
      MaterialTtsStatus.loading => ('音声生成中...（タップで停止）', Icons.volume_up),
      MaterialTtsStatus.playing => ('再生中...（タップで停止）', Icons.stop),
      MaterialTtsStatus.error => ('音声エラー（タップで再試行）', Icons.volume_up),
      MaterialTtsStatus.idle => ('音声で聞く', Icons.volume_up),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _toggle,
            icon: status == MaterialTtsStatus.loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(icon),
            label: Text(label),
          ),
        ),
        if (status == MaterialTtsStatus.error) ...[
          const SizedBox(height: 6),
          Text(
            '音声を再生できませんでした。テキストでお読みください。',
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
