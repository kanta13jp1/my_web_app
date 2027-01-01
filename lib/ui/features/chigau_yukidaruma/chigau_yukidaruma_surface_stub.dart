import 'package:flutter/material.dart';

class ChigauYukidarumaSurface extends StatelessWidget {
  const ChigauYukidarumaSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ちがうゆきだるまはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
