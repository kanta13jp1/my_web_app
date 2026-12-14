import 'package:flutter/material.dart';

/// Scroll-triggered reveal wrapper for landing page sections.
///
/// Follows the reveal-on-scroll pattern that is standard on modern
/// landing pages (Linear / Stripe / Framer templates): a section fades
/// in and rises slightly the first time it enters the viewport instead
/// of sitting statically on the page. The animation runs once; after a
/// section is revealed it stays fully visible.
///
/// The wrapper listens to the page [ScrollController] and checks its
/// own position after layout and on every scroll change. When the
/// platform requests reduced motion (`MediaQuery.disableAnimations`),
/// the child is shown immediately with no animation at all.
class LandingScrollReveal extends StatefulWidget {
  final ScrollController scrollController;
  final Widget child;

  const LandingScrollReveal({
    super.key,
    required this.scrollController,
    required this.child,
  });

  @override
  State<LandingScrollReveal> createState() => _LandingScrollRevealState();
}

class _LandingScrollRevealState extends State<LandingScrollReveal> {
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_checkVisibility);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
  }

  @override
  void didUpdateWidget(LandingScrollReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_checkVisibility);
      if (!_revealed) {
        widget.scrollController.addListener(_checkVisibility);
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _checkVisibility(),
        );
      }
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_checkVisibility);
    super.dispose();
  }

  void _checkVisibility() {
    if (_revealed || !mounted) return;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final top = renderObject.localToGlobal(Offset.zero).dy;
    // Reveal once the top edge is inside the viewport, with a small
    // margin so the motion is seen instead of already finished.
    if (top < viewportHeight * 0.92) {
      widget.scrollController.removeListener(_checkVisibility);
      setState(() => _revealed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    if (!_revealed) {
      // Layout can move a section into view without any scroll event
      // (viewport resize, orientation change, full-page capture), so
      // re-check after this frame is laid out as well.
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
    }
    return AnimatedOpacity(
      opacity: _revealed ? 1 : 0,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      // Keep the section in the semantics tree while it is still
      // transparent: the content is part of the page, so assistive
      // technology must be able to reach it before (and while) the
      // reveal animation runs.
      alwaysIncludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _revealed ? 0 : 24, 0),
        child: widget.child,
      ),
    );
  }
}
