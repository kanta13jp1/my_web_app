import 'package:flutter/material.dart';

class ManekkoLightSurface extends StatelessWidget {
  const ManekkoLightSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'まねっこライトはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
