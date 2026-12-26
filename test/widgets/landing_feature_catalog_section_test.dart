import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/landing_feature_catalog_section.dart';

const _features = <LandingFeatureEntry>[
  (Icons.star, '0xFF4F46E5', '機能A', '説明Aです。'),
  (Icons.memory, '0xFF10B981', '機能B', '説明Bです。'),
  (Icons.hub, '0xFFA855F7', '機能C', '説明Cです。'),
  (Icons.timer, '0xFFF59E0B', '機能D', '説明Dです。'),
  (Icons.pets, '0xFF7E22CE', '機能E', '説明Eです。'),
  (Icons.code, '0xFF0F172A', '機能F', '説明Fです。'),
  (Icons.school, '0xFF4338CA', '機能G', '説明Gです。'),
];

Widget _wrap({required double width, required Widget child}) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('lays out three columns on a wide surface', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        width: 1200,
        child: const LandingFeatureCatalogGrid(features: _features),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('landing_feature_catalog_grid')),
      findsOneWidget,
    );
    for (var i = 0; i < _features.length; i++) {
      expect(
        find.byKey(Key('landing_feature_catalog_card_$i')),
        findsOneWidget,
      );
      expect(find.text(_features[i].$3), findsOneWidget);
      expect(find.text(_features[i].$4), findsOneWidget);
    }

    final firstRowTop = tester.getTopLeft(find.text('機能A')).dy;
    expect(tester.getTopLeft(find.text('機能B')).dy, firstRowTop);
    expect(tester.getTopLeft(find.text('機能C')).dy, firstRowTop);
    expect(
      tester.getTopLeft(find.text('機能B')).dx,
      greaterThan(tester.getTopLeft(find.text('機能A')).dx),
    );
    // 4th card wraps to the second row.
    expect(
      tester.getTopLeft(find.text('機能D')).dy,
      greaterThan(firstRowTop),
    );
    expect(tester.takeException(), isNull);
  });

  Future<void> verifyNarrow(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        width: width,
        child: const LandingFeatureCatalogGrid(features: _features),
      ),
    );
    await tester.pumpAndSettle();

    final left = tester.getTopLeft(find.text('機能A')).dx;
    var previousTop = tester.getTopLeft(find.text('機能A')).dy;
    for (final title in ['機能B', '機能C', '機能D']) {
      final topLeft = tester.getTopLeft(find.text(title));
      expect(topLeft.dx, left);
      expect(topLeft.dy, greaterThan(previousTop));
      previousTop = topLeft.dy;
    }
    expect(tester.takeException(), isNull);
  }

  testWidgets('falls back to a single column on a narrow surface',
      (tester) => verifyNarrow(tester, 360));
  testWidgets('keeps the single column at 344 logical pixels',
      (tester) => verifyNarrow(tester, 344));

  testWidgets('lifts the card while the pointer hovers it', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        width: 1200,
        child: const LandingFeatureCatalogGrid(features: _features),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('landing_feature_catalog_card_0'));
    AnimatedContainer cardSurface() => tester.widget<AnimatedContainer>(
          find.descendant(of: card, matching: find.byType(AnimatedContainer)),
        );
    BoxDecoration surfaceDecoration() =>
        cardSurface().decoration! as BoxDecoration;

    expect(surfaceDecoration().boxShadow, isNull);
    expect(cardSurface().transform!.getTranslation().y, 0);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();

    expect(surfaceDecoration().boxShadow, isNotNull);
    expect(surfaceDecoration().boxShadow, isNotEmpty);
    expect(cardSurface().transform!.getTranslation().y, -3);

    await gesture.moveTo(const Offset(1350, 950));
    await tester.pumpAndSettle();

    expect(surfaceDecoration().boxShadow, isNull);
    expect(cardSurface().transform!.getTranslation().y, 0);
    expect(tester.takeException(), isNull);
  });
}
