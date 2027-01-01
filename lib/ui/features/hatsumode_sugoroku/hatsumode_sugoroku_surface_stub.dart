import 'package:flutter/material.dart';

class HatsumodeSugorokuSurface extends StatelessWidget {
  const HatsumodeSugorokuSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'はつもうで すごろくはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
