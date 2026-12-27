import 'package:flutter/material.dart';

class YukihoriTreasureSurface extends StatelessWidget {
  const YukihoriTreasureSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ゆきほりトレジャーはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
