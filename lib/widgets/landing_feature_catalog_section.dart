import 'package:flutter/material.dart';

/// One entry in the landing page feature catalog:
/// (icon, accent color hex, title, description).
typedef LandingFeatureEntry = (IconData, String, String, String);

/// Responsive card grid for the landing page feature catalog.
///
/// Follows the feature-grid pattern used by Linear / Notion landing pages:
/// the catalog reads as uniform cards instead of one long single-column
/// list. Column count adapts to the available width (3 / 2 / 1) and cards
/// in the same row share a height so the grid rhythm stays even.
class LandingFeatureCatalogGrid extends StatelessWidget {
  final List<LandingFeatureEntry> features;

  const LandingFeatureCatalogGrid({super.key, required this.features});

  int _columnsFor(double width) {
    if (width >= 840) return 3;
    if (width >= 560) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _columnsFor(constraints.maxWidth);
        final rows = <Widget>[];
        for (var start = 0; start < features.length; start += columns) {
          final end = (start + columns).clamp(0, features.length);
          final slice = features.sublist(start, end);
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < columns; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    if (i < slice.length)
                      Expanded(
                        child: _LandingFeatureCard(
                          key: Key(
                            'landing_feature_catalog_card_${start + i}',
                          ),
                          entry: slice[i],
                        ),
                      )
                    else
                      const Expanded(child: SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          );
          if (end < features.length) {
            rows.add(const SizedBox(height: 14));
          }
        }
        return Column(
          key: const Key('landing_feature_catalog_grid'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

class _LandingFeatureCard extends StatefulWidget {
  final LandingFeatureEntry entry;

  const _LandingFeatureCard({super.key, required this.entry});

  @override
  State<_LandingFeatureCard> createState() => _LandingFeatureCardState();
}

class _LandingFeatureCardState extends State<_LandingFeatureCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final (icon, colorHex, title, description) = widget.entry;
    final color = Color(int.parse(colorHex));
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _hovered ? -3 : 0, 0),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F1E7),
          border: Border.all(
            color: _hovered ? const Color(0xFFB45F42) : const Color(0xFFD6CFC4),
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: _hovered
              ? const [
                  BoxShadow(
                    color: Color(0x1F101D2B),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
                height: 1.45,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              description,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF64748B),
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
