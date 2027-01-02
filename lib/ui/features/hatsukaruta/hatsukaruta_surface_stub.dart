import 'package:flutter/material.dart';

class HatsukarutaSurface extends StatelessWidget {
  const HatsukarutaSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'はつかるたはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
