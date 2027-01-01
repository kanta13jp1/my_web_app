import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/features/chigau_yukidaruma/chigau_yukidaruma_surface.dart';

/// A leaf route: no AI requests, persistence, authentication or billing changes.
class ChigauYukidarumaPage extends StatelessWidget {
  const ChigauYukidarumaPage({super.key});

  static const assetPath = '/games/chigau-yukidaruma/index.html';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ちがうゆきだるま'),
        actions: [
          IconButton(
            tooltip: 'ゲームを別タブで開く',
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
      body: const SafeArea(child: ChigauYukidarumaSurface()),
    );
  }
}
