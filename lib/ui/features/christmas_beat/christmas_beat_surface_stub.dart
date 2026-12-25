import 'package:flutter/material.dart';

class ChristmasBeatSurface extends StatelessWidget {
  const ChristmasBeatSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'クリスマスビートはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
