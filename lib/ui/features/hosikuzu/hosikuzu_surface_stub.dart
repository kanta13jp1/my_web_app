import 'package:flutter/material.dart';

class HosikuzuSurface extends StatelessWidget {
  const HosikuzuSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ほしくずキャッチはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
