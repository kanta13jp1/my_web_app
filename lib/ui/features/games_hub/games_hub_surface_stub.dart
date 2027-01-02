import 'package:flutter/material.dart';

class GamesHubSurface extends StatelessWidget {
  const GamesHubSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'まいにち1本ゲームはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
