import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/blog_reading_theme.dart';

void main() {
  Future<void> pumpTopBar(
    WidgetTester tester, {
    required double width,
    double contentMaxWidth = BlogReadingTheme.listMaxWidth,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: BlogTopBar(contentMaxWidth: contentMaxWidth),
        ),
      ),
    );
  }

  testWidgets('wide window: trial button right edge aligns to the list column',
      (tester) async {
    await pumpTopBar(tester, width: 1200);
    // Column = 720 + gutter 24*2 = 768, centered in 1200:
    // right edge = (1200 + 768) / 2 - 24 = 960.
    final rect = tester.getRect(find.byKey(const Key('blog_top_trial_button')));
    expect(rect.right, closeTo(960, 0.5));
  });

  testWidgets('article width: trial button aligns to the article column',
      (tester) async {
    await pumpTopBar(
      tester,
      width: 1200,
      contentMaxWidth: BlogReadingTheme.articleMaxWidth,
    );
    // Column = 680 + 48 = 728: right edge = (1200 + 728) / 2 - 24 = 940.
    final rect = tester.getRect(find.byKey(const Key('blog_top_trial_button')));
    expect(rect.right, closeTo(940, 0.5));
  });

  testWidgets('narrow window: bar spans the full width minus the gutter',
      (tester) async {
    await pumpTopBar(tester, width: 500);
    final rect = tester.getRect(find.byKey(const Key('blog_top_trial_button')));
    expect(rect.right, closeTo(500 - 16, 0.5));
  });

  testWidgets('narrow window: short trial label still says it is free',
      (tester) async {
    await pumpTopBar(tester, width: 500);
    expect(find.text(BlogTrialButton.compactLabel), findsOneWidget);
    expect(find.text(BlogTrialButton.wideLabel), findsNothing);
    expect(BlogTrialButton.compactLabel, contains('無料'));
  });

  testWidgets('wide window: trial button shows the full label', (tester) async {
    await pumpTopBar(tester, width: 1200);
    expect(find.text(BlogTrialButton.wideLabel), findsOneWidget);
    expect(find.text(BlogTrialButton.compactLabel), findsNothing);
  });

  testWidgets('smallest phone width: top bar does not overflow',
      (tester) async {
    await pumpTopBar(
      tester,
      width: 320,
      contentMaxWidth: BlogReadingTheme.articleMaxWidth,
    );
    expect(tester.takeException(), isNull);
    expect(find.text(BlogTrialButton.compactLabel), findsOneWidget);
  });

  testWidgets('tapping the site name navigates to the top page',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/blog',
        routes: {
          '/': (_) => const Scaffold(body: Text('top page stub')),
          '/blog': (_) => const Scaffold(appBar: BlogTopBar()),
        },
      ),
    );
    expect(find.byType(BlogTopBar), findsOneWidget);

    await tester.tap(find.byKey(const Key('blog_top_home_link')));
    await tester.pumpAndSettle();

    expect(find.text('top page stub'), findsOneWidget);
    expect(find.byType(BlogTopBar), findsNothing);
  });

  testWidgets('390px phone: home link is present, tappable, and no overflow',
      (tester) async {
    await pumpTopBar(tester, width: 390);
    expect(tester.takeException(), isNull);

    final link = find.byKey(const Key('blog_top_home_link'));
    expect(link, findsOneWidget);
    expect(tester.getSize(link).height, greaterThanOrEqualTo(44));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.button == true &&
            w.properties.label == 'トップページへ戻る',
      ),
      findsOneWidget,
    );
    expect(find.text(BlogTrialButton.compactLabel), findsOneWidget);
  });
}
