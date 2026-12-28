import 'package:flutter/material.dart';

class YukidamaMatoSurface extends StatelessWidget {
  const YukidamaMatoSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ゆきだま的あてはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
