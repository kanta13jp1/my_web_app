import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/models/public_memo.dart';
import 'package:my_web_app/pages/public_memo_detail_page.dart';
import 'package:my_web_app/services/public_memo_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

PublicMemoService _mockMemoService({required Map<String, dynamic> memoRow}) {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      if (request.url.path.endsWith('/rest/v1/public_memos') &&
          request.method == 'GET') {
        return http.Response(
          jsonEncode(memoRow),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
          request: request,
        );
      }
      if (request.url.path.endsWith('/rest/v1/memo_likes') &&
          request.method == 'GET') {
        return http.Response(
          'null',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
          request: request,
        );
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'reactions': <String, int>{},
          'userReactions': <String>[],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
        request: request,
      );
    }),
  );
  return PublicMemoService(client);
}

Map<String, dynamic> _sampleMemoRow() => <String, dynamic>{
      'id': 15,
      'note_id': 99,
      'user_id': 'author-1',
      'title': '週次レビュー型テンプレート',
      'content': '> [!TIP]\n> 毎週日曜に振り返る\n\n- [ ] 今週の成果',
      'category': 'テンプレート',
      'like_count': 2,
      'view_count': 10,
      'is_public': true,
      'published_at': '2026-11-26T10:00:00Z',
      'created_at': '2026-11-26T10:00:00Z',
      'updated_at': '2026-11-26T10:00:00Z',
    };

void main() {
  for (final clipboardDenied in [false, true]) {
    testWidgets(
      'PublicMemoDetailPage copies the entire body or offers manual copy '
      'when clipboardDenied=$clipboardDenied',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final memoRow = _sampleMemoRow();
        final body = '\n${memoRow['content']}\n\n'
            '${List.filled(60, '- リスト項目').join('\n')}\n\n最終行\n';
        memoRow['content'] = body;
        String? copiedText;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform,
            (call) async {
          if (call.method == 'Clipboard.setData') {
            if (clipboardDenied) throw PlatformException(code: 'copy_fail');
            copiedText = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: PublicMemoDetailPage(
              memoId: 15,
              publicMemoService: _mockMemoService(memoRow: memoRow),
              currentUserIdOverride: '',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('全文をコピー'));
        await tester.pumpAndSettle();

        if (clipboardDenied) {
          expect(find.text('本文を選択してコピー'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) => widget is SelectableText && widget.data == body,
            ),
            findsOneWidget,
          );
          expect(find.text('全文をコピーしました'), findsNothing);
        } else {
          expect(copiedText, body);
          expect(find.text('全文をコピーしました'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('PublicMemoDetailPage hides copy for a blank body', (
    tester,
  ) async {
    final memoRow = _sampleMemoRow()..['content'] = ' \n ';
    await tester.pumpWidget(
      MaterialApp(
        home: PublicMemoDetailPage(
          memoId: 15,
          publicMemoService: _mockMemoService(memoRow: memoRow),
          currentUserIdOverride: '',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('全文をコピー'), findsNothing);
    expect(find.text('This memo does not have body text yet.'), findsOneWidget);
  });

  testWidgets(
    'PublicMemoDetailPage renders MarkdownPreview and signup CTA when logged out',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PublicMemoDetailPage(
            memoId: 15,
            publicMemoService: _mockMemoService(memoRow: _sampleMemoRow()),
            currentUserIdOverride: '',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('週次レビュー型テンプレート'), findsOneWidget);
      expect(find.text('TIP'), findsOneWidget);
      expect(find.text('毎週日曜に振り返る'), findsOneWidget);
      expect(find.text('Create account to save ideas'), findsOneWidget);
      expect(find.byKey(PublicMemoDetailPage.cloneButtonKey), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PublicMemoDetailPage triggers template clone callback when signed in',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      PublicMemo? clonedTarget;
      await tester.pumpWidget(
        MaterialApp(
          home: PublicMemoDetailPage(
            memoId: 15,
            publicMemoService: _mockMemoService(memoRow: _sampleMemoRow()),
            currentUserIdOverride: 'signed-in-user',
            cloneMemoOverride: (memo) async {
              clonedTarget = memo;
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cloneButton = find.byKey(PublicMemoDetailPage.cloneButtonKey);
      expect(cloneButton, findsOneWidget);
      await tester.tap(cloneButton);
      await tester.pumpAndSettle();

      expect(clonedTarget?.id, 15);
      expect(clonedTarget?.title, '週次レビュー型テンプレート');
      expect(tester.takeException(), isNull);
    },
  );
}
