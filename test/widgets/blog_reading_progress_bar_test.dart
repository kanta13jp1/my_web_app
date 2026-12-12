import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/blog_reading_theme.dart';

void main() {
  Future<void> pumpBar(WidgetTester tester, double progress) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: BlogReadingProgressBar(progress: progress),
          ),
        ),
      ),
    );
  }

  double fillWidth(WidgetTester tester) =>
      tester.getSize(find.byKey(const Key('blog_reading_progress_fill'))).width;

  testWidgets('進捗 0 では帯が出ない', (tester) async {
    await pumpBar(tester, 0);
    expect(fillWidth(tester), 0);
  });

  testWidgets('進捗 0.5 で帯が半分の幅になる', (tester) async {
    await pumpBar(tester, 0.5);
    expect(fillWidth(tester), 200);
  });

  testWidgets('進捗 1 で帯が全幅になり、範囲外は丸める', (tester) async {
    await pumpBar(tester, 1);
    expect(fillWidth(tester), 400);
    await pumpBar(tester, 1.4);
    expect(fillWidth(tester), 400);
    await pumpBar(tester, -0.2);
    expect(fillWidth(tester), 0);
  });
}
