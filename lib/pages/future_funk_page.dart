import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/features/future_funk/future_funk_surface.dart';

/// A leaf route: no AI requests, persistence, authentication or billing changes.
class FutureFunkPage extends StatelessWidget {
  const FutureFunkPage({super.key});

  static const assetPath = '/music/future-funk/index.html';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Future Funk'),
        actions: [
          IconButton(
            tooltip: 'Future Funkを別タブで開く',
            icon: const Icon(Icons.open_in_new),
            onPressed: () async {
              final opened = await launchUrl(
                Uri.base.resolve(assetPath),
                webOnlyWindowName: '_blank',
              );
              if (!opened && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('別タブを開けませんでした。')),
                );
              }
            },
          ),
        ],
      ),
      body: const SafeArea(child: FutureFunkSurface()),
    );
  }
}
