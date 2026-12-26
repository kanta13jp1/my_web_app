import 'package:flutter/material.dart';

class OtoshidamaMazeSurface extends StatelessWidget {
  const OtoshidamaMazeSurface({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'おとしだまめいろはWeb版のmy_web_appで利用できます。',
            textAlign: TextAlign.center,
          ),
        ),
      );
}
