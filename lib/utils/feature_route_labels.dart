import 'dart:async';

import '../data/home_system_fixed.dart';
import 'feature_tap_logger.dart';

/// 「最近使った機能 / よく使われる機能」に集計しないルート。
/// 認証・アプリシェル・ホーム自体など、機能チップとして並べる対象外の導線。
const Set<String> _nonFeatureRoutes = <String>{
  '/',
  '/login',
  '/home',
  '/landing',
  '/maintenance',
  // Retired compatibility URL. It resolves to the canonical home route.
  '/app-analytics-dashboard',
};

/// 旧導線や重複実装から、利用者に見せる正規機能へ集約する対応表。
///
/// 旧 URL 自体は [generateAppRoute] で引き続き受け付ける。一方、利用履歴まで
/// 旧 URL のまま保存すると「最近使った機能 / よく使われる機能」に同じ機能が
/// 複数表示されるため、計測上は必ず正規 route に寄せる。
const Map<String, String> kCanonicalFeatureRouteAliases = <String, String>{
  '/ai-summarizer': '/ai-writing-assistant',
  '/pdf-document-analyzer': '/ai-writing-assistant',
  '/autonomous-ops': '/autonomous-ops-console',
  '/billing': '/subscription-billing',
  '/comparison': '/competitors',
  '/contact': '/user-manual',
  '/expense-tracker': '/asset-management',
  '/faq': '/user-manual',
  '/features': '/user-manual',
  '/gemini-university': '/ai-university',
  '/goal-tracker': '/life-goals',
  '/guitar-studio': '/guitar-recording-studio',
  '/habit-gamification': '/daily-habits',
  '/help': '/user-manual',
  '/local-election-schedule': '/local-election-700',
  '/mindmap': '/mind-map',
  '/musubi': '/social-feed',
  '/notes': '/note-list',
  '/one-in-two-out': '/one-in-two-out-assist',
  '/pomodoro-timer': '/focus-timer',
  '/pricing': '/subscription-billing',
  '/referral-program': '/referral',
  '/search': '/ai-search',
  '/stats': '/rewards',
  '/support': '/user-manual',
  '/tokushoho': '/tokusho',
  '/social-media-scheduler': '/social-scheduler',
  '/travel-itinerary': '/travel-planner',
  '/video-ad-generator': '/viral-ad-generator',
  '/viral-video-generator': '/viral-ad-generator',
  '/wip-limit': '/digest-queue',
  // まいにち1本ゲームの静的URL (/games/<slug>) は正規ルート (/<slug>) へ集約する。
  // 静的URLのまま履歴に残ると generateAppRoute に無くランディングへ落ち、
  // ラベルも slug 英語化するため (Yukidama Mato チップ不具合 2027-01-02)。
  '/games/manekko-light': '/manekko-light',
  '/games/pittari-stop': '/pittari-stop',
  '/games/speed-keisan': '/speed-keisan',
  '/games/slide-puzzle': '/slide-puzzle',
  '/games/block-kuzushi': '/block-kuzushi',
  '/games/kyusu-splash': '/kyusu-splash',
  '/games/yuki-usagi-run': '/yuki-usagi-run',
  '/games/christmas-beat': '/christmas-beat',
  '/games/otoshidama-maze': '/otoshidama-maze',
  '/games/yukihori-treasure': '/yukihori-treasure',
  '/games/yukidama-mato': '/yukidama-mato',
  '/games/chigau-yukidaruma': '/chigau-yukidaruma',
  '/games/osouji-bunbetsu': '/osouji-bunbetsu',
  '/games/hatsumode-sugoroku': '/hatsumode-sugoroku',
  '/games/hatsukaruta': '/hatsukaruta',
  '/games/osechi-tower': '/osechi-tower',
  '/games/hosikuzu': '/hosikuzu',
};

const Map<String, String> _consolidatedFeatureLabels = <String, String>{
  '/typing-game': 'ことばのタイピング',
  '/daily-number-game': '日替わり数字当て',
  '/sea-shelter': '潮灯のシェルター',
  '/palm-reading': '手相AI占い',
  '/flow-city': '交通実験室 · FLOW CITY',
  '/kinetic-forge': '描画実験室 · KINETIC FORGE',
  '/lumen-path': '光の道 · LUMEN PATH',
  '/sound-bloom': '音と光の庭 · SOUND BLOOM',
  '/aero-lab': '3D実験室 · AERO LAB',
  '/games': 'まいにち1本ゲーム',
  '/manekko-light': 'まねっこライト',
  '/pittari-stop': 'ぴったりストップ',
  '/speed-keisan': 'スピードけいさん',
  '/slide-puzzle': 'すらいどパズル',
  '/block-kuzushi': 'ブロックくずし',
  '/future-funk': 'Future Funk',
  '/kyusu-splash': '急須スプラッシュ',
  '/yuki-usagi-run': 'ゆきうさぎラン',
  '/christmas-beat': 'クリスマスビート',
  '/otoshidama-maze': 'おとしだまめいろ',
  '/yukihori-treasure': 'ゆきほりトレジャー',
  '/yukidama-mato': 'ゆきだま的あて',
  '/chigau-yukidaruma': 'ちがうゆきだるま',
  '/osouji-bunbetsu': 'おおそうじぶんべつ',
  '/hatsumode-sugoroku': 'はつもうで すごろく',
  '/hatsukaruta': 'はつかるた',
  '/osechi-tower': 'おせちタワー',
  '/hosikuzu': 'ほしくずキャッチ',
  '/neon-showcase': 'Gemini 4 作品館 · NEON SHOWCASE',
  '/ai-observability': 'AI 可観測性',
  '/ai-writing-assistant': 'AI文章・要約・PDFアシスタント',
  '/ai-university-toeic': 'AI大学 TOEIC対策',
  '/art-museums': '全国の美術館',
  '/asset-management': '資産・家計管理',
  '/autonomous-ops-console': '自律オペレーションコンソール',
  '/cfo-office': '財務・資産管理 (CFO)',
  '/custom-task-list': 'AI カスタムタスクリスト',
  '/focus-timer': '集中タイマー',
  '/import': 'データインポート',
  '/life-goals': '人生目標管理',
  '/local-election-700': '2027 統一地方選 700必達管理室',
  '/daily-habits': '毎日の習慣',
  '/mind-map': 'マインドマップ',
  '/note-editor': 'ノート作成',
  '/note-navigation': 'ノートナビゲーション',
  '/one-in-two-out-assist': '1 In 2 Out UI整理アシスト',
  '/philosophy': '自分株式会社とは',
  '/privacy': 'プライバシーポリシー',
  '/procrastination-reset': '先延ばしリセット',
  '/pillar-records': '生活系柱の実施記録',
  '/meal-log': '食事ログ',
  '/proactive-form-check': '入力チェックアシスタント',
  '/profile-settings': 'プロフィール設定',
  '/project-gantt': 'WBS ガントチャート',
  '/public-memos': '公開メモ',
  '/reading-list': '読書リスト',
  '/referral': '友達招待・紹介プログラム',
  '/rewards': '実績・リワード',
  '/social-feed': 'MUSUBI ソーシャル',
  '/social-scheduler': 'SNS投稿スケジューラー',
  '/subscription-billing': 'サブスクリプション管理',
  '/terms': '利用規約',
  '/tokusho': '特定商取引法に基づく表記',
  '/user-manual': 'ユーザーマニュアル・FAQ',
  '/travel-planner': '旅行プランナー',
  '/viral-ad-generator': 'バイラル広告ジェネレーター',
  '/digest-queue': '消化してから次へ',
  '/jwenv-lab': 'Jwenv WebGPU Lab',
  '/vibe-sim-lab': 'Vibe Sim 物理破綻診断ラボ',
};

/// 別名 route を、履歴・おすすめ・表示名で共通利用する正規 route に変換する。
String canonicalFeatureRoutePath(String route) =>
    kCanonicalFeatureRouteAliases[route] ?? route;

Map<String, String>? _labelCache;

/// route -> ラベルの参照表。`kHomeSystemFixed`(主要固定機能)から構築する。
///
/// home ツールカタログ由来の機能は `_runTrackedAction` 側が日本語タイトルで
/// 既に利用記録しており、かつ `Navigator.push`(= `onGenerateRoute` を通らない)
/// ため、ここでカタログを import する必要はない。重いページ群の import を避ける
/// ことで VM テストでも安全に評価できる。
Map<String, String> _featureRouteLabels() {
  return _labelCache ??= <String, String>{
    for (final f in kHomeSystemFixed) f.route: f.label,
    ..._consolidatedFeatureLabels,
  };
}

/// route からラベルを解決する。固定機能に無ければ slug を整形して返す。
String featureLabelForRoute(String route) {
  final parsedPath = Uri.tryParse(route)?.path;
  final path = parsedPath == null || parsedPath.isEmpty ? route : parsedPath;
  final canonicalPath = canonicalFeatureRoutePath(path);
  return _featureRouteLabels()[canonicalPath] ?? _titleFromRoute(canonicalPath);
}

/// 利用履歴のチップ表示用ラベルを解決する。
///
/// DB に過去の英語ラベルが残っていても、正規辞書に日本語ラベルがある場合は
/// そちらを優先して表記ゆれや日英混在を防ぐ。
String resolveRecentFeatureLabel(String route, String storedLabel) {
  final parsedPath = Uri.tryParse(route)?.path;
  final path = parsedPath == null || parsedPath.isEmpty ? route : parsedPath;
  final canonicalPath = canonicalFeatureRoutePath(path);
  final canonicalLabel = _featureRouteLabels()[canonicalPath];
  if (canonicalLabel != null) return canonicalLabel;
  final trimmed = storedLabel.trim();
  return trimmed.isNotEmpty ? trimmed : _titleFromRoute(canonicalPath);
}

String _titleFromRoute(String route) {
  final segments = route.split('/').where((part) => part.isNotEmpty).toList();
  if (segments.isEmpty) return route;
  return segments.last
      .split('-')
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');
}

/// named route 遷移を利用履歴 (`user_feature_usage`) に記録する共通フック。
///
/// `MaterialApp.onGenerateRoute` から全ての `Navigator.pushNamed` 遷移に対して
/// 呼ばれ、トップページの 5-tier（最近使った / よく使われる）へ反映される。
/// これまで home tier チップ等の一部導線でしか記録されず、主要導線の
/// 直叩き `pushNamed` が履歴に残らなかった機能不全を解消する。
void recordFeatureRouteNavigation(String? routeName) {
  if (routeName == null || routeName.isEmpty) return;
  final path = Uri.tryParse(routeName)?.path ?? routeName;
  if (path.isEmpty || _nonFeatureRoutes.contains(path)) return;
  final canonicalPath = canonicalFeatureRoutePath(path);
  unawaited(
    recordFeatureTap(canonicalPath, featureLabelForRoute(canonicalPath)),
  );
}
