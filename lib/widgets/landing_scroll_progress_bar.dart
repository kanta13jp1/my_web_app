import 'package:flutter/material.dart';

/// Thin scroll progress bar shown directly under the landing page
/// header.
///
/// Follows the top progress bar pattern used by Linear / Vercel and
/// long-form editorial pages: a slim bar in the brand gradient that
/// fills in proportion to how far the page has been scrolled, giving
/// readers a sense of position on a long page. Purely visual — it
/// carries no semantics and changes no navigation or data.
class LandingScrollProgressBar extends StatefulWidget {
  final ScrollController scrollController;

  const LandingScrollProgressBar({super.key, required this.scrollController});

  @override
  State<LandingScrollProgressBar> createState() =>
      _LandingScrollProgressBarState();
}

class _LandingScrollProgressBarState extends State<LandingScrollProgressBar> {
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_updateProgress);
  }

  @override
  void didUpdateWidget(LandingScrollProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_updateProgress);
      widget.scrollController.addListener(_updateProgress);
      _updateProgress();
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_updateProgress);
    super.dispose();
  }

  void _updateProgress() {
    if (!mounted || !widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    final maxExtent = position.maxScrollExtent;
    final next = maxExtent <= 0
        ? 0.0
        : (widget.scrollController.offset / maxExtent).clamp(0.0, 1.0);
    // Scroll events fire far more often than the bar visibly changes;
    // only rebuild when the filled fraction actually moves.
    if ((next - _progress).abs() < 0.002) return;
    setState(() => _progress = next);
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        key: const Key('landing_scroll_progress'),
        height: 3,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: _progress,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFF0E5D0), Color(0xFFEF8E67)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
