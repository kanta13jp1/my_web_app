import 'package:flutter/material.dart';

class OsechiTowerSurface extends StatelessWidget {
  const OsechiTowerSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'おせちタワーはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
