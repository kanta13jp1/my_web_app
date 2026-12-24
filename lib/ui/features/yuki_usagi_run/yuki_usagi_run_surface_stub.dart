import 'package:flutter/material.dart';

class YukiUsagiRunSurface extends StatelessWidget {
  const YukiUsagiRunSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ゆきうさぎランはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
