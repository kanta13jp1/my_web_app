import 'package:flutter/material.dart';

class SlidePuzzleSurface extends StatelessWidget {
  const SlidePuzzleSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'すらいどパズルはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
