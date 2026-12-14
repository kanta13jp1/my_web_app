import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/blog_page.dart';

void main() {
  testWidgets('一覧の読み込み中に記事行の骨格スケルトンを表示する', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: BlogListSkeleton()),
            ],
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('blog_list_skeleton')), findsOneWidget);

    // 明滅アニメーションを進めても例外なく描画できる。
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('blog_list_skeleton')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('狭幅でもスケルトンがはみ出さない', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: BlogListSkeleton()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('blog_list_skeleton')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
