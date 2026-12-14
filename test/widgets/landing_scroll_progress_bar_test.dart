import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/landing_scroll_progress_bar.dart';

void main() {
  testWidgets('fills the bar in proportion to the scroll offset',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: LandingScrollProgressBar(scrollController: controller),
            ),
          ),
          body: SingleChildScrollView(
            controller: controller,
            child: const SizedBox(height: 3000),
          ),
        ),
      ),
    );
    await tester.pump();

    FractionallySizedBox bar() => tester.widget<FractionallySizedBox>(
          find.descendant(
            of: find.byKey(const Key('landing_scroll_progress')),
            matching: find.byType(FractionallySizedBox),
          ),
        );

    expect(bar().widthFactor, 0);

    controller.jumpTo(600);
    await tester.pump();
    final midway = bar().widthFactor!;
    expect(midway, greaterThan(0));
    expect(midway, lessThan(1));

    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(bar().widthFactor, 1);
    expect(tester.takeException(), isNull);
  });
}
