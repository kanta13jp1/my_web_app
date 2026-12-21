import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/local_smart_cleanup_page.dart';
import 'package:my_web_app/pages/windows_app_install_page.dart';

void main() {
  testWidgets(
    '最新版 button opens windows-companion-latest ZIP URL matching WindowsAppInstallPage',
    (tester) async {
      final openedUrls = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: LocalSmartCleanupPage(
            urlOpener: openedUrls.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final latestButton = find.text('最新版');
      await tester.ensureVisible(latestButton);
      await tester.pumpAndSettle();
      await tester.tap(latestButton);
      await tester.pumpAndSettle();

      expect(openedUrls, <String>[WindowsAppInstallPage.latestZipUrl]);
      expect(
        openedUrls.single,
        contains(
          '/releases/download/windows-companion-latest/jibun-windows-companion.zip',
        ),
      );
      expect(openedUrls.single, isNot(contains('/releases/latest/download/')));
      expect(tester.takeException(), isNull);
    },
  );
}
