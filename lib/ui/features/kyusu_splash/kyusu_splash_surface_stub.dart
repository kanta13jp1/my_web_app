import 'package:flutter/material.dart';

class KyusuSplashSurface extends StatelessWidget {
  const KyusuSplashSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '急須スプラッシュはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
