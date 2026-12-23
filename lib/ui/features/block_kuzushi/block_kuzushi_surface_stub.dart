import 'package:flutter/material.dart';

class BlockKuzushiSurface extends StatelessWidget {
  const BlockKuzushiSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ブロックくずしはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
