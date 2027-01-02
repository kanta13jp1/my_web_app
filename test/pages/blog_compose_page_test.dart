import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:my_web_app/pages/blog_compose_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const owner = '00000000-0000-4000-8000-000000000001';
const postId = '00000000-0000-4000-8000-0000000000aa';
const origin = 'http://127.0.0.1:9999';
const coverA = 'https://x.test/a.png';

// blog_posts の読み込み (GET) と更新 (PATCH) だけに答える合成フィクスチャ。
class BlogPostsHttp extends http.BaseClient {
  Completer<void>? loadGate;
  var failLoad = false;
  Map<String, dynamic> postRow = {};

  /// PATCH の応答で返す行 (空 = RLS などで 0 行更新)。
  List<Map<String, dynamic>> updatedRows = [];
  final patchBodies = <Map<String, dynamic>>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Object body = {'message': 'fixture rejects this request'};
    var status = 404;
    if (request.url.origin == origin &&
        request.url.path == '/rest/v1/blog_posts') {
      if (request.method == 'GET') {
        if (loadGate != null) await loadGate!.future;
        status = failLoad ? 503 : 200;
        body = failLoad ? {'message': 'synthetic read failed'} : postRow;
      } else if (request.method == 'PATCH') {
        final bytes = await request.finalize().toBytes();
        patchBodies.add(
          Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map),
        );
        status = 200;
        body = updatedRows;
      }
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }
}

void main() {
  final client = BlogPostsHttp();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: origin,
      publishableKey: 'synthetic-only',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
    await Supabase.instance.client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'synthetic-local-token-not-valid-on-any-server',
        'token_type': 'bearer',
        'user': {
          'id': owner,
          'aud': 'authenticated',
          'app_metadata': {},
          'user_metadata': {},
          'created_at': '2027-01-01T00:00:00Z',
        },
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  setUp(() {
    client
      ..loadGate = null
      ..failLoad = false
      ..updatedRows = []
      ..patchBodies.clear()
      ..postRow = {
        'id': postId,
        'title': '既存の記事',
        'content': '本文',
        'status': 'draft',
        'tags': <String>[],
        'cover_image_url': null,
        'cover_image_alt': null,
      };
  });

  Future<void> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (settings) => MaterialPageRoute(
          settings: const RouteSettings(arguments: {'id': postId}),
          builder: (_) => const BlogComposePage(),
        ),
      ),
    );
  }

  VoidCallback? onPressedOf(WidgetTester tester, Key key) =>
      tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed;

  testWidgets('cover and save stay disabled until the existing post loads',
      (tester) async {
    client.loadGate = Completer<void>();
    await pumpEditor(tester);
    await tester.pump();

    expect(find.byKey(const Key('blog_compose_loading')), findsOneWidget);
    expect(onPressedOf(tester, const Key('blog_heading_image_pick')), isNull);
    expect(onPressedOf(tester, const Key('blog_compose_save')), isNull);

    client.loadGate!.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('blog_compose_loading')), findsNothing);
    expect(find.text('既存の記事'), findsOneWidget);
    expect(
      onPressedOf(tester, const Key('blog_heading_image_pick')),
      isNotNull,
    );
    expect(onPressedOf(tester, const Key('blog_compose_save')), isNotNull);
  });

  testWidgets('a failed load shows the error and keeps editing locked',
      (tester) async {
    client.failLoad = true;
    await pumpEditor(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('blog_compose_load_error')), findsOneWidget);
    expect(onPressedOf(tester, const Key('blog_heading_image_pick')), isNull);
    expect(onPressedOf(tester, const Key('blog_compose_save')), isNull);
    expect(client.patchBodies, isEmpty);
  });

  testWidgets('0 updated rows is an error and the cover change stays pending',
      (tester) async {
    client.postRow = {
      ...client.postRow,
      'cover_image_url': coverA,
      'cover_image_alt': '海',
    };
    await pumpEditor(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('blog_heading_image_remove')));
    await tester.pump();

    // RLS で対象外 (別画面で公開済みになった等) → 0 行更新。
    client.updatedRows = [];
    await tester.tap(find.byKey(const Key('blog_compose_save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('記事を保存できませんでした'), findsOneWidget);
    expect(find.text('下書きを更新しました'), findsNothing);
    expect(client.patchBodies.single['cover_image_url'], isNull);
    expect(client.patchBodies.single.containsKey('cover_image_url'), isTrue);

    // 失敗後も削除は未保存のまま残り、次の保存で再び送られる。
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
        .removeCurrentSnackBar();
    client.updatedRows = [
      {'id': postId},
    ];
    await tester.tap(find.byKey(const Key('blog_compose_save')));
    await tester.pumpAndSettle();
    expect(find.text('下書きを更新しました'), findsOneWidget);
    expect(client.patchBodies, hasLength(2));
    expect(client.patchBodies.last.containsKey('cover_image_url'), isTrue);
    expect(client.patchBodies.last['cover_image_url'], isNull);

    // 保存に成功したら基準が更新され、もう cover は送らない。
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
        .removeCurrentSnackBar();
    await tester.tap(find.byKey(const Key('blog_compose_save')));
    await tester.pumpAndSettle();
    expect(client.patchBodies, hasLength(3));
    expect(client.patchBodies.last.containsKey('cover_image_url'), isFalse);
  });
}
