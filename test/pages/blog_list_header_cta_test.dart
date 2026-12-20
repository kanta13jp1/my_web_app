import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/blog_page.dart';
import 'package:my_web_app/widgets/blog_reading_theme.dart';

class _PushRecorder extends NavigatorObserver {
  final pushed = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
  }
}

void main() {
  testWidgets('一覧冒頭の無料体験導線に確認ポイントを出し、体験セクションへ直行する', (tester) async {
    final recorder = _PushRecorder();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [recorder],
        initialRoute: '/blog',
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => settings.name == '/blog'
              ? const Scaffold(body: BlogListHeaderCta())
              : Scaffold(body: Text('route:${settings.name}')),
        ),
      ),
    );
    recorder.pushed.clear();

    expect(find.text('無料で1件AI体験を試す'), findsOneWidget);
    // 押す前の確認ポイント（登録不要・無料で1件・約1分）を記事末尾・一覧末尾と揃える。
    expect(
      find.byKey(const Key('blog_header_trial_cta_points')),
      findsOneWidget,
    );
    for (final point in BlogTrialCtaPoints.points) {
      expect(find.text(point), findsOneWidget);
    }

    await tester.tap(find.byKey(const Key('blog_header_trial_cta')));
    await tester.pumpAndSettle();

    final route = blogTrialRouteFor(BlogTrialPlacement.listHeader);
    expect(recorder.pushed, [route]);
    expect(find.text('route:$route'), findsOneWidget);
  });
}
