import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/blog_page.dart';

class _PushRecorder extends NavigatorObserver {
  final pushed = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
  }
}

void main() {
  testWidgets('一覧末尾の無料体験導線がトップへ遷移する', (tester) async {
    final recorder = _PushRecorder();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [recorder],
        initialRoute: '/blog',
        routes: {
          '/': (_) => const Scaffold(body: Text('home')),
          '/blog': (_) => const Scaffold(body: BlogListFooterCta()),
        },
      ),
    );
    recorder.pushed.clear();

    expect(find.byKey(const Key('blog_list_footer_cta')), findsOneWidget);
    expect(find.text('無料で1件AI体験を試す'), findsOneWidget);

    await tester.tap(find.byKey(const Key('blog_list_footer_trial_button')));
    await tester.pumpAndSettle();

    expect(recorder.pushed, ['/']);
    expect(find.text('home'), findsOneWidget);
  });
}
