import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/utils/feature_route_labels.dart';

void main() {
  group('featureLabelForRoute', () {
    test('system-fixed なルートは日本語ラベルを返す', () {
      // kHomeSystemFixed 由来。Supabase 未初期化でも参照できる。
      expect(featureLabelForRoute('/site-guide-ai'), 'サイト案内AI');
      expect(featureLabelForRoute('/ai-university'), 'AI大学');
      expect(featureLabelForRoute('/ai-university-toeic'), 'AI大学 TOEIC対策');
      expect(featureLabelForRoute('/release-notes'), 'Release Notes');
      expect(featureLabelForRoute('/procrastination-reset'), '先延ばしリセット');
      expect(
        featureLabelForRoute('/proactive-form-check'),
        '入力チェックアシスタント',
      );
      expect(featureLabelForRoute('/custom-task-list'), 'AI カスタムタスクリスト');
    });

    test('未知ルートは slug を Title Case に整形してフォールバックする', () {
      expect(
        featureLabelForRoute('/guitar-recording-studio'),
        'Guitar Recording Studio',
      );
      expect(featureLabelForRoute('/personality-test'), 'Personality Test');
    });

    test('クエリ付きでも path 部分のラベルになる', () {
      expect(
        featureLabelForRoute('/release-notes?from=header'),
        'Release Notes',
      );
    });

    test('旧 route は統合後の日本語ラベルになる', () {
      expect(featureLabelForRoute('/mindmap'), 'マインドマップ');
      expect(featureLabelForRoute('/pomodoro-timer'), '集中タイマー');
      expect(
        featureLabelForRoute('/referral-program?from=legacy'),
        '友達招待・紹介プログラム',
      );
      expect(featureLabelForRoute('/video-ad-generator'), 'バイラル広告ジェネレーター');
      expect(featureLabelForRoute('/wip-limit'), '消化してから次へ');
      expect(featureLabelForRoute('/habit-gamification'), '毎日の習慣');
      expect(featureLabelForRoute('/goal-tracker'), '人生目標管理');
      expect(featureLabelForRoute('/stats'), '実績・リワード');
      expect(featureLabelForRoute('/ai-summarizer'), 'AI文章・要約・PDFアシスタント');
      expect(
        featureLabelForRoute('/pdf-document-analyzer'),
        'AI文章・要約・PDFアシスタント',
      );
      expect(
        featureLabelForRoute('/local-election-schedule'),
        '2027 統一地方選 700必達管理室',
      );
      expect(featureLabelForRoute('/faq'), 'ユーザーマニュアル・FAQ');
      expect(featureLabelForRoute('/pricing'), 'サブスクリプション管理');
      expect(featureLabelForRoute('/tokushoho'), '特定商取引法に基づく表記');
    });

    test('ゲーム一覧ハブは slug の英語でなく日本語ラベルになる', () {
      expect(featureLabelForRoute('/games'), 'まいにち1本ゲーム');
    });

    test('静的ゲームURLは正規ルートの日本語ラベルになる', () {
      expect(featureLabelForRoute('/games/yukidama-mato'), 'ゆきだま的あて');
      expect(featureLabelForRoute('/games/hatsukaruta'), 'はつかるた');
      expect(
        resolveRecentFeatureLabel('/games/yukidama-mato', 'Yukidama Mato'),
        'ゆきだま的あて',
      );
    });
  });

  group('canonicalFeatureRoutePath', () {
    test('重複 route を正規機能へ集約する', () {
      expect(canonicalFeatureRoutePath('/mindmap'), '/mind-map');
      expect(canonicalFeatureRoutePath('/pomodoro-timer'), '/focus-timer');
      expect(canonicalFeatureRoutePath('/referral-program'), '/referral');
      expect(
        canonicalFeatureRoutePath('/social-media-scheduler'),
        '/social-scheduler',
      );
      expect(canonicalFeatureRoutePath('/travel-itinerary'), '/travel-planner');
      expect(
        canonicalFeatureRoutePath('/video-ad-generator'),
        '/viral-ad-generator',
      );
      expect(
        canonicalFeatureRoutePath('/viral-video-generator'),
        '/viral-ad-generator',
      );
      expect(canonicalFeatureRoutePath('/wip-limit'), '/digest-queue');
      expect(
        canonicalFeatureRoutePath('/games/yukidama-mato'),
        '/yukidama-mato',
      );
      expect(canonicalFeatureRoutePath('/games/hatsukaruta'), '/hatsukaruta');
      expect(canonicalFeatureRoutePath('/games/hosikuzu'), '/hosikuzu');
      expect(canonicalFeatureRoutePath('/habit-gamification'), '/daily-habits');
      expect(canonicalFeatureRoutePath('/goal-tracker'), '/life-goals');
      expect(canonicalFeatureRoutePath('/stats'), '/rewards');
      expect(
        canonicalFeatureRoutePath('/ai-summarizer'),
        '/ai-writing-assistant',
      );
      expect(
        canonicalFeatureRoutePath('/pdf-document-analyzer'),
        '/ai-writing-assistant',
      );
      expect(
        canonicalFeatureRoutePath('/local-election-schedule'),
        '/local-election-700',
      );
      expect(canonicalFeatureRoutePath('/comparison'), '/competitors');
      expect(canonicalFeatureRoutePath('/contact'), '/user-manual');
      expect(canonicalFeatureRoutePath('/faq'), '/user-manual');
      expect(canonicalFeatureRoutePath('/features'), '/user-manual');
      expect(canonicalFeatureRoutePath('/help'), '/user-manual');
      expect(
        canonicalFeatureRoutePath('/guitar-studio'),
        '/guitar-recording-studio',
      );
      expect(canonicalFeatureRoutePath('/pricing'), '/subscription-billing');
      expect(canonicalFeatureRoutePath('/search'), '/ai-search');
      expect(canonicalFeatureRoutePath('/support'), '/user-manual');
      expect(canonicalFeatureRoutePath('/tokushoho'), '/tokusho');
    });

    test('正規 route と未知 route は変更しない', () {
      expect(canonicalFeatureRoutePath('/focus-timer'), '/focus-timer');
      expect(canonicalFeatureRoutePath('/unknown-feature'), '/unknown-feature');
    });
  });

  group('resolveRecentFeatureLabel', () {
    test('正規ラベルがあるルートは旧英語保存ラベルより日本語ラベルを優先する', () {
      expect(
        resolveRecentFeatureLabel(
          '/local-election-schedule',
          'Local Election 700',
        ),
        '2027 統一地方選 700必達管理室',
      );
      expect(
        resolveRecentFeatureLabel('/ai-observability', 'Ai Observability'),
        'AI 可観測性',
      );
      expect(
        resolveRecentFeatureLabel('/profile-settings', 'Profile Settings'),
        'プロフィール設定',
      );
      expect(
        resolveRecentFeatureLabel('/import', 'Import'),
        'データインポート',
      );
      expect(
        resolveRecentFeatureLabel('/project-gantt', 'Project Gantt'),
        'WBS ガントチャート',
      );
      expect(
        resolveRecentFeatureLabel('/terms', 'Terms'),
        '利用規約',
      );
      expect(
        resolveRecentFeatureLabel('/philosophy', 'Philosophy'),
        '自分株式会社とは',
      );
      expect(
        resolveRecentFeatureLabel('/privacy', 'Privacy'),
        'プライバシーポリシー',
      );
      expect(
        resolveRecentFeatureLabel('/note-editor', 'Note Editor'),
        'ノート作成',
      );
      expect(
        resolveRecentFeatureLabel('/asset-management', 'Asset Management'),
        '資産・家計管理',
      );
      expect(
        resolveRecentFeatureLabel('/cfo-office', 'Cfo Office'),
        '財務・資産管理 (CFO)',
      );
      expect(
        resolveRecentFeatureLabel('/reading-list', 'Reading List'),
        '読書リスト',
      );
      expect(resolveRecentFeatureLabel('/games', 'Games'), 'まいにち1本ゲーム');
    });

    test('未知ルートは保存済みラベルを活かす', () {
      expect(
        resolveRecentFeatureLabel('/custom-tool', 'カスタムツール'),
        'カスタムツール',
      );
    });
  });
}
