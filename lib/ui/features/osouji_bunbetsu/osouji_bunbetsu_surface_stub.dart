import 'package:flutter/material.dart';

class OsoujiBunbetsuSurface extends StatelessWidget {
  const OsoujiBunbetsuSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'おおそうじぶんべつはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
