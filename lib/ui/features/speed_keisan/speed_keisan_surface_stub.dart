import 'package:flutter/material.dart';

class SpeedKeisanSurface extends StatelessWidget {
  const SpeedKeisanSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'スピードけいさんはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
