// ignore_for_file: require_trailing_commas

import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/data/dpj_official_endorsements.dart';
import 'package:my_web_app/data/kokumin_local_candidate_counter.dart';
import 'package:my_web_app/data/kokumin_representative_announcement.dart';
import 'package:my_web_app/data/repositories/official_endorsement_repository.dart';
import 'package:my_web_app/models/local_election_plan.dart';
import 'package:my_web_app/models/local_election_reality.dart';
import 'package:my_web_app/models/public_memo.dart';
import 'package:my_web_app/services/local_election_share_service.dart';
import 'package:my_web_app/ui/features/election_victory/widgets/kokumin_representative_announcement_card.dart';
import 'package:my_web_app/ui/features/election_victory/widgets/official_endorsement_scope_note.dart';
import 'package:my_web_app/ui/features/election_victory/widgets/official_endorsement_summary_card.dart';
import 'package:my_web_app/widgets/election_x_post_composer_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late LocalElectionShareService service;

  setUpAll(() async {
    await initializeDateFormatting('ja_JP');
    service = LocalElectionShareService(
      SupabaseClient('https://example.supabase.co', 'test-anon-key'),
    );
  });

  LocalElectionRealitySnapshot buildSnapshot() {
    return LocalElectionRealitySnapshot.fromJson(<String, dynamic>{
      'fetchedAt': '2026-03-28T09:00:00.000Z',
      'baselineCurrentLocalMembers': 340,
      'officialCurrentLocalMembers': 333,
      'targetLocalMembers': 700,
      'baselineNetIncreaseRequired': 360,
      'actualNetIncreaseRequired': 367,
      'official2023FirstHalfWins': 62,
      'official2023SecondHalfWins': 121,
      'official2023TotalWins': 183,
      'aiSummary': '地方議員数は333人で、700まで残り367人です。',
      'aiAlerts': <String>['議員不在県の穴埋めが必要です。'],
      'aiStrategicNotes': <String>['全県連に月次KPIを割り振る必要があります。'],
      'sources': <Map<String, dynamic>>[
        <String, dynamic>{
          'label': 'Official members',
          'url': 'https://new-kokumin.jp/member',
          'category': 'official',
        },
      ],
      'prefectures': <Map<String, dynamic>>[
        <String, dynamic>{
          'prefecture': '東京都',
          'sourceUrl': 'https://example.com/tokyo',
          'currentMembers': 43,
          'prefecturalAssemblyMembers': 9,
          'municipalAssemblyMembers': 34,
        },
        <String, dynamic>{
          'prefecture': '香川県',
          'sourceUrl': 'https://example.com/kagawa',
          'currentMembers': 23,
          'prefecturalAssemblyMembers': 5,
          'municipalAssemblyMembers': 18,
        },
        <String, dynamic>{
          'prefecture': '鳥取県',
          'sourceUrl': 'https://example.com/tottori',
          'currentMembers': 0,
          'prefecturalAssemblyMembers': 0,
          'municipalAssemblyMembers': 0,
        },
        <String, dynamic>{
          'prefecture': '島根県',
          'sourceUrl': 'https://example.com/shimane',
          'currentMembers': 3,
          'prefecturalAssemblyMembers': 1,
          'municipalAssemblyMembers': 2,
        },
      ],
      'members': <Map<String, dynamic>>[
        <String, dynamic>{
          'prefecture': '東京都',
          'sourceUrl': 'https://example.com/tokyo',
          'detailUrl': 'https://example.com/member/a',
          'name': '東京サンプル',
          'kana': 'とうきょうさんぷる',
          'constituency': '千代田区',
          'municipality': '千代田区',
          'assemblyLabel': '区議会',
          'assemblyCategory': 'municipal',
          'electionCountLabel': '2期',
          'age': 45,
          'profile': '市民活動と政策提言に取り組んできた。',
        },
        <String, dynamic>{
          'prefecture': '香川県',
          'sourceUrl': 'https://example.com/kagawa',
          'detailUrl': 'https://example.com/member/b',
          'name': '香川サンプル',
          'kana': 'かがわさんぷる',
          'constituency': '高松市',
          'municipality': '高松市',
          'assemblyLabel': '市議会',
          'assemblyCategory': 'municipal',
          'electionCountLabel': '1期',
        },
      ],
    });
  }

  LocalElectionRealitySnapshot buildWeekendSnapshot() {
    return LocalElectionRealitySnapshot.fromJson(<String, dynamic>{
      'fetchedAt': '2026-04-08T09:00:00.000Z',
      'officialCurrentLocalMembers': 333,
      'actualNetIncreaseRequired': 367,
      'upcomingSchedules': <Map<String, dynamic>>[
        <String, dynamic>{
          'electionName': 'This Weekend Mayor Race',
          'prefecture': 'Tokyo',
          'municipality': 'Chiyoda',
          'electionCategory': 'chief',
          'voteDate': '2026-04-12',
          'announcementDate': '2026-04-05',
          'detailUrl': 'https://example.com/this-weekend',
          'officialCandidateSourceUrl': 'https://example.com/source',
          'seatCount': 1,
          'totalCandidateCount': 2,
          'kokuminCandidateCount': 0,
          'kokuminCandidateNames': <String>[],
          'kokuminCandidateStatuses': <String>[],
          'kokuminCandidateXHandles': <String>[],
        },
        <String, dynamic>{
          'electionName': 'Second Weekend Assembly Race',
          'prefecture': 'Osaka',
          'municipality': 'Sakai',
          'electionCategory': 'assembly',
          'voteDate': '2026-04-19',
          'announcementDate': '2026-04-12',
          'detailUrl': 'https://example.com/second-weekend',
          'officialCandidateSourceUrl': 'https://example.com/source',
          'seatCount': 20,
          'totalCandidateCount': 24,
          'kokuminCandidateCount': 0,
          'kokuminCandidateNames': <String>[],
          'kokuminCandidateStatuses': <String>[],
          'kokuminCandidateXHandles': <String>[],
        },
        <String, dynamic>{
          'electionName': 'Third Weekend Safe Race',
          'prefecture': 'Kyoto',
          'municipality': 'Uji',
          'electionCategory': 'assembly',
          'voteDate': '2026-04-26',
          'announcementDate': '2026-04-19',
          'detailUrl': 'https://example.com/third-weekend',
          'officialCandidateSourceUrl': 'https://example.com/source',
          'seatCount': 18,
          'totalCandidateCount': 18,
          'kokuminCandidateCount': 1,
          'kokuminCandidateNames': <String>['Sample Candidate'],
          'kokuminCandidateStatuses': <String>['公認'],
          'kokuminCandidateXHandles': <String>['sample_candidate'],
        },
      ],
    });
  }

  LocalElectionRealitySnapshot buildSnapshotWithLiveIntelligence({
    String asOf = dpjOfficialEndorsementSourceAsOf,
    int recommendationCount = 9,
  }) {
    final json = buildSnapshot().toJson();
    json['electionIntelligence'] = <String, dynamic>{
      'schemaVersion': 1,
      'selectedMode': 'local',
      'modes': <Map<String, dynamic>>[],
      'goals': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'local_members_700',
          'mode': 'local',
          'title': '地方議員700人',
          'metric': 'local_member_count',
          'currentValue': 333,
          'targetValue': 700,
          'unit': '人',
          'deadlineLabel': '次期統一地方選終了時',
          'sourceUrl': 'https://example.com/goal',
          'sourcePublishedAt': '2026-07-14',
          'verificationStatus': 'verified',
        },
      ],
      'achievements': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'unified_local_election_wins_2023',
          'mode': 'local',
          'title': '2023年統一地方選 当選者',
          'metric': 'unified_local_election_wins_2023',
          'value': 183,
          'unit': '人',
          'periodLabel': '2023年統一地方選',
          'sourceUrls': <String>['https://example.com/result'],
        },
      ],
      'officialEndorsements': <String, dynamic>{
        'sourceUrl': 'https://new-kokumin.jp/local-election-list',
        'sourceAsOf': asOf,
        'sourceCountsComplete': true,
        'sourceDocumentSha256': List<String>.filled(64, 'b').join(),
        'totalCount': 220,
        'incumbentCount': 103,
        'newcomerCount': 108,
        'formerCount': 9,
        'recommendationCount': recommendationCount,
        'prefectureCount': 1,
        'prefecturalCount': 0,
        'municipalCount': 220,
        'prefectures': <Map<String, dynamic>>[
          {
            'prefecture': '東京',
            'totalCount': 220,
            'incumbentCount': 103,
            'newcomerCount': 108,
            'formerCount': 9,
            'prefecturalCount': 0,
            'municipalCount': 220,
          },
        ],
      },
    };
    return LocalElectionRealitySnapshot.fromJson(json);
  }

  LocalElectionPlanDashboard buildPlan() {
    return LocalElectionPlanDashboard(
      currentLocalMembers: 333,
      targetLocalMembers: 700,
      previousUnifiedElectionWins: 183,
      previousUnifiedElectionFirstHalfWins: 62,
      previousUnifiedElectionSecondHalfWins: 121,
      updatedAt: DateTime(2026, 4, 22, 10, 30),
      prefectures: const <LocalElectionPrefecturePlan>[
        LocalElectionPrefecturePlan(
          prefecture: '東京都',
          region: '関東',
          additionalSeatTarget: 12,
          incumbentRetentionTarget: 43,
          focusMunicipalityCount: 20,
          newCandidateTarget: 15,
          endorsementDeadlineMonth: '2026-09',
          closeRaceSupportRounds: 8,
          currentMembers: 43,
          scheduledElectionCount: 3,
          announcedCandidateCount: 6,
          confirmedCandidateCount: 4,
          prefectureChairName: '川合孝典',
          prefectureSecretaryGeneralName: '石黒たつお',
          prefectureOfficerSourceUrl:
              'https://www.new-kokumin.tokyo/2025/10/yakuin2025/',
          cdpLocalMembers: 83,
          ldpLocalMembers: 362,
        ),
        LocalElectionPrefecturePlan(
          prefecture: '香川県',
          region: '四国',
          additionalSeatTarget: 5,
          incumbentRetentionTarget: 23,
          focusMunicipalityCount: 9,
          newCandidateTarget: 7,
          endorsementDeadlineMonth: '2026-08',
          closeRaceSupportRounds: 4,
          currentMembers: 23,
          scheduledElectionCount: 2,
          announcedCandidateCount: 3,
          confirmedCandidateCount: 2,
          cdpLocalMembers: 20,
          ldpLocalMembers: 112,
          endorsementConfirmed: true,
        ),
      ],
    );
  }

  test('buildDraft creates full election public memo payload', () {
    final snapshot = buildSnapshot();
    final draft = service.buildDraft(
      snapshot: snapshot,
      members: snapshot.members,
    );

    expect(draft.noteId, greaterThan(0));
    expect(draft.title, contains('2026/03/28'));
    expect(draft.content, contains('国民民主党 地方議員集計'));
    expect(draft.content, contains('公式地方議員数: 333人'));
    expect(draft.content, contains('700まで残り: 367人'));
    expect(
      draft.content,
      contains('次回統一地方選(2027/04/11目安)まであと379日'),
    );
    expect(draft.content, contains('AI要約'));
    expect(draft.content, contains('アラート'));
    expect(draft.content, contains('全都道府県内訳'));
    expect(draft.content, contains('現職地方議員名簿'));
    expect(draft.content, contains('公式ソース'));
    expect(draft.content, contains('🔴 鳥取県'));
    expect(draft.content, contains('🟡 島根県'));
    expect(draft.metadata['type'], LocalElectionShareService.metadataType);
    expect(draft.metadata['officialCurrentLocalMembers'], 333);
    expect(draft.metadata['daysUntilNextUnifiedLocalElection'], 379);
    expect(draft.metadata['nextUnifiedLocalElectionTargetDate'], '2027/04/11');
    expect(draft.metadata['missingPrefectureCount'], greaterThanOrEqualTo(1));
  });

  test('generated memo source key keeps the synthetic draft identity', () {
    expect(
      LocalElectionShareService.generatedMemoSourceKey(90000007002027),
      'local-election:90000007002027',
    );
  });

  LocalElectionRealitySnapshot buildSnapshotWithCdpFallbackAlert() {
    return LocalElectionRealitySnapshot.fromJson(<String, dynamic>{
      'fetchedAt': '2026-03-28T09:00:00.000Z',
      'officialCurrentLocalMembers': 333,
      'actualNetIncreaseRequired': 367,
      'aiSummary': '地方議員数は333人です。',
      'aiAlerts': <String>[
        '議員不在県の穴埋めが必要です。',
        '立憲民主党との地方議員数の比較は今回取得していません。',
      ],
      'prefectures': <Map<String, dynamic>>[
        <String, dynamic>{
          'prefecture': '東京都',
          'sourceUrl': 'https://example.com/tokyo',
          'currentMembers': 43,
          'prefecturalAssemblyMembers': 9,
          'municipalAssemblyMembers': 34,
        },
        <String, dynamic>{
          'prefecture': '香川県',
          'sourceUrl': 'https://example.com/kagawa',
          'currentMembers': 23,
          'prefecturalAssemblyMembers': 5,
          'municipalAssemblyMembers': 18,
        },
      ],
    });
  }

  test('buildDraft syncs CDP benchmark from plan batch values', () {
    final snapshot = buildSnapshotWithCdpFallbackAlert();
    final plan = buildPlan();
    final draft = service.buildDraft(
      snapshot: snapshot,
      members: snapshot.members,
      plan: plan,
    );

    // 注視ポイント: 立憲フォールバック行がバッチ地力差行へ差し替わる。
    expect(
      draft.content,
      contains('立憲民主党との地力差（上位）：東京都+40 / 香川県-3。'),
    );
    expect(draft.content, isNot(contains('今回取得していません')));
    // 非立憲の注視ポイントは残る。
    expect(draft.content, contains('議員不在県の穴埋めが必要です。'));
    // 全都道府県内訳: 各県の立憲参考が plan のバッチ値へ。
    expect(draft.content, contains('立憲参考 83人'));
    expect(draft.content, contains('立憲参考 20人'));
    // metadata: 解決済み立憲値の合計 (83 + 20)。
    expect(draft.metadata['cdpLocalMembers'], 103);
  });

  test('buildDraft keeps fallback alert and zero CDP when plan is absent', () {
    final snapshot = buildSnapshotWithCdpFallbackAlert();
    final draft = service.buildDraft(
      snapshot: snapshot,
      members: snapshot.members,
    );

    // plan 無し = 後方互換: 差し替えなし・立憲参考は snapshot 由来の 0。
    expect(draft.content, contains('今回取得していません'));
    expect(draft.content, isNot(contains('立憲民主党との地力差（上位）')));
    expect(draft.content, contains('立憲参考 0人'));
    expect(draft.metadata['cdpLocalMembers'], 0);
  });

  test('buildXShareText includes public note link and alert counts', () {
    final snapshot = buildSnapshot();
    final shareText = service.buildXShareText(
      snapshot: snapshot,
      publicUrl: 'https://example.com/public-memo?id=10',
    );

    expect(shareText, contains('国民民主党の地方議員数 2026/03/28'));
    expect(shareText, contains('次回統一地方選(2027/04/11目安)まであと379日'));
    expect(shareText, contains('🔴議員不在'));
    expect(shareText, contains('🟡要強化'));
    expect(shareText, contains('https://example.com/public-memo?id=10'));
  });

  test(
    'tally X thread places the election link before the prefecture breakdown and roster',
    () {
      final snapshot = buildSnapshot();
      final posts = service.buildTallyXThread(snapshot: snapshot);

      expect(posts, hasLength(4));
      expect(posts.first, contains('国民民主党 地方議員集計'));
      expect(posts.first, contains('公式地方議員数: 333人'));
      expect(posts.first, contains('次回統一地方選(2027/04/11目安)まであと'));
      expect(posts.first, contains('公認予定候補（公認のみ）: 463件'));
      expect(
        posts.first,
        contains('候補者・予定候補者: 532人(現職198/新人320/元職14)'),
      );
      expect(posts.first, contains('※党公式ページ集計（公認・推薦・内定を含む）'));
      // 集計本文は候補者カウンタ行を含むため長文投稿前提（上限はスレッド予算）。
      expect(
        LocalElectionShareService.xWeightedLength(posts.first),
        lessThanOrEqualTo(4000),
      );
      expect(posts.first, isNot(contains('https://')));
      expect(
        posts[1],
        'この集計の元データは、無料アプリ「自分株式会社」で公開しています。'
        '議員名・自治体名で検索でき、他党との人数比較や公認予定候補の最新状況も確認できます。'
        '投稿の集計よりアプリのほうが更新が早いです。\n'
        '▶ https://my-web-app-b67f4.web.app/local-election-700',
      );
      expect(
        LocalElectionShareService.xWeightedLength(posts[1]),
        lessThanOrEqualTo(280),
      );
      expect(posts[2], contains('県連別地方議員数・集計詳細'));
      expect(posts[2], contains('全都道府県内訳'));
      expect(posts[2], contains('東京都 地方議員 43人'));
      expect(posts[2], contains('香川県 地方議員 23人'));
      expect(posts[2], contains('公認予定候補（公認のみ）:'));
      expect(posts[2], contains('候補者・予定候補者: 532人'));
      expect(posts[2], contains('出典確認日:'));
      expect(posts[2], isNot(contains('https://')));
      for (final member in snapshot.members) {
        expect(posts[3], contains('${member.prefecture} 現職地方議員'));
        expect(posts[3], contains(member.name));
      }
      expect(posts[3], isNot(contains('https://')));
    },
  );

  test(
    'tally X thread renders the injected candidate counter instead of the baseline',
    () {
      final snapshot = buildSnapshot();
      const customCounter = KokuminLocalCandidateCounter(
        sourceUrl: 'https://new-kokumin.jp/election-local',
        sourceAsOf: '2026-12-20',
        totalCount: 600,
        incumbentCount: 200,
        newcomerCount: 380,
        formerCount: 20,
        candidateRecordCount: 600,
        latestDecisionOn: '2026-12-18',
      );

      final posts = service.buildTallyXThread(
        snapshot: snapshot,
        candidateCounter: customCounter,
      );

      // 生成文面は注入されたカウンタ値に従う（ベースライン 532 の直書きではない）。
      expect(
        posts.first,
        contains('候補者・予定候補者: 600人(現職200/新人380/元職20)'),
      );
      expect(posts.first, isNot(contains('候補者・予定候補者: 532人')));
      expect(posts[2], contains('候補者・予定候補者: 600人'));
      expect(posts[2], contains('2026/12/20現在'));
    },
  );

  test('tally X thread splits a long roster without omitting members', () {
    final snapshot = LocalElectionRealitySnapshot.fromJson({
      ...buildSnapshot().toJson(),
      'members': List.generate(
        420,
        (index) => {
          'prefecture': index < 210 ? '東京都' : '香川県',
          'name': '議員${index.toString().padLeft(3, '0')}さん',
          'municipality': 'サンプル市',
          'assemblyLabel': '市議会',
          'electionCountLabel': '2期',
        },
      ),
    });
    final posts = service.buildTallyXThread(snapshot: snapshot);
    final roster = posts.where((post) => post.startsWith('◽️ 国民民主党')).toList();

    expect(roster.length, greaterThan(1));
    for (final post in roster) {
      expect(post, startsWith('◽️ 国民民主党'));
      expect(
        LocalElectionShareService.xWeightedLength(post),
        lessThanOrEqualTo(4000),
      );
    }
    final rosterText = roster.join('\n');
    for (final member in snapshot.members) {
      expect(member.name.allMatches(rosterText), hasLength(1));
    }
    expect(rosterText, contains('サンプル市 / 市議会'));
  });

  test(
    'tally X thread has no empty roster reply when no members are loaded',
    () {
      final snapshot = LocalElectionRealitySnapshot.fromJson({
        ...buildSnapshot().toJson(),
        'members': <Map<String, Object?>>[],
      });

      final posts = service.buildTallyXThread(snapshot: snapshot);

      expect(posts, hasLength(3));
      expect(posts.first, isNot(contains('名簿')));
      expect(posts.any((post) => post.startsWith('◽️ 国民民主党')), isFalse);
      expect(posts[2], contains('県連別地方議員数・集計詳細'));

      final bareSnapshot = LocalElectionRealitySnapshot.fromJson({
        ...snapshot.toJson(),
        'prefectures': <Map<String, Object?>>[],
      });
      expect(service.buildTallyXThread(snapshot: bareSnapshot), hasLength(2));
    },
  );

  testWidgets('tally composer copies the first reply on a phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final snapshot = buildSnapshot();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElectionXPostComposerDialog(
            snapshot: snapshot,
            shareService: service,
            isTally: true,
          ),
        ),
      ),
    );

    expect(find.text('集計本文'), findsOneWidget);
    expect(find.text('最初の返信・アプリ案内'), findsOneWidget);
    expect(find.byTooltip('Xで投稿'), findsNothing);
    final copyReply = find.byTooltip('コピー').at(1);
    await tester.ensureVisible(copyReply);
    await tester.tap(copyReply);
    await tester.pumpAndSettle();

    expect(clipboard, service.buildTallyXThread(snapshot: snapshot)[1]);
    expect(tester.takeException(), isNull);
  });

  test('buildXPostLongText carries the full post-A tally within the cap', () {
    // R24: API 投稿(growth-hub x.post)経路の本文。集計ノート全文=実測 3.2K
    // のポストA構造がそのまま入り、末尾に公開ノート URL が付く。
    final snapshot = buildSnapshot();
    final text = service.buildXPostLongText(
      snapshot: snapshot,
      members: snapshot.members,
      publicUrl: 'https://example.com/public-memo?id=10',
    );

    expect(text, contains('国民民主党 地方議員集計 2026/03/28'));
    expect(text, contains('取得日時:'));
    expect(text, contains('公式地方議員数: 333人'));
    expect(text, contains('700まで残り: 367人'));
    expect(text, contains('現職地方議員名簿'));
    expect(text, contains('全都道府県の内訳と現職名簿の公開ノート:'));
    expect(text, contains('https://example.com/public-memo?id=10'));
    // 上限は X 実測の加重文字数(CJK=2)で守る(code unit 数ではない)。
    expect(
      LocalElectionShareService.xWeightedLength(text),
      lessThanOrEqualTo(24000),
    );
  });

  test('xWeightedLength doubles CJK per twitter-text weighting', () {
    expect(LocalElectionShareService.xWeightedLength('abc'), 3);
    expect(LocalElectionShareService.xWeightedLength('あいう'), 6);
    expect(LocalElectionShareService.xWeightedLength('a議員1人'), 8);
  });

  test(
      'buildXPostLongText truncates at a roster section boundary when over cap',
      () {
    final snapshot = buildSnapshot();
    final full = service.buildXPostLongText(
      snapshot: snapshot,
      members: snapshot.members,
      publicUrl: '',
    );
    final fullWeighted = LocalElectionShareService.xWeightedLength(full);
    final capped = service.buildXPostLongText(
      snapshot: snapshot,
      members: snapshot.members,
      publicUrl: 'https://example.com/public-memo?id=10',
      maxWeightedChars: fullWeighted - 50,
    );

    expect(
      LocalElectionShareService.xWeightedLength(capped),
      lessThanOrEqualTo(fullWeighted - 50),
    );
    expect(capped, contains('(文字数上限のため名簿の続きは公開ノートへ)'));
    expect(capped, contains('https://example.com/public-memo?id=10'));
    // 冒頭のデータレポート骨格は必ず残る。
    expect(capped, contains('公式地方議員数: 333人'));
  });

  test('buildXPostLongText omits the note-link cue when no public URL exists',
      () {
    final snapshot = buildSnapshot();
    final full = service.buildXPostLongText(
      snapshot: snapshot,
      members: snapshot.members,
      publicUrl: '',
    );
    final capped = service.buildXPostLongText(
      snapshot: snapshot,
      members: snapshot.members,
      publicUrl: '',
      maxWeightedChars: LocalElectionShareService.xWeightedLength(full) - 50,
    );

    // URL の無い投稿に「続きは公開ノートへ」というリンク無し誘導を残さない。
    expect(capped, isNot(contains('公開ノートへ')));
    expect(capped, contains('(文字数上限のため名簿は途中まで)'));
  });

  test('buildXShareIntentUri separates the body text and shared URL', () {
    final snapshot = buildSnapshot();
    final uri = service.buildXShareIntentUri(
      snapshot: snapshot,
      publicUrl: 'https://example.com/public-memo?id=10',
    );

    expect(
        '${uri.scheme}://${uri.host}${uri.path}', 'https://x.com/intent/tweet');
    expect(uri.queryParameters['url'], 'https://example.com/public-memo?id=10');
    expect(
      uri.queryParameters['text'],
      isNot(contains('https://example.com/public-memo?id=10')),
    );
    expect(
      uri.queryParameters['text'],
      contains('国民民主党の地方議員数'),
    );
  });

  test('buildPrefectureKpiXShareText summarizes prefecture KPI and CDP gap',
      () {
    const plan = LocalElectionPrefecturePlan(
      prefecture: '東京都',
      region: '関東',
      additionalSeatTarget: 12,
      incumbentRetentionTarget: 43,
      focusMunicipalityCount: 20,
      newCandidateTarget: 15,
      endorsementDeadlineMonth: '2026-09',
      closeRaceSupportRounds: 8,
      currentMembers: 43,
      scheduledElectionCount: 3,
      cdpLocalMembers: 83,
    );
    const reality = LocalElectionPrefectureReality(
      prefecture: '東京都',
      sourceUrl: 'https://example.com/tokyo',
      currentMembers: 45,
      prefecturalAssemblyMembers: 9,
      municipalAssemblyMembers: 36,
      cdpLocalMembers: 83,
    );

    final shareText = service.buildPrefectureKpiXShareText(
      plan: plan,
      reality: reality,
      publicUrl:
          'https://example.com/public/local-election-700?prefecture=tokyo',
    );

    expect(shareText, contains('東京都 県連KPI'));
    expect(shareText, contains('現職 45人'));
    expect(shareText, contains('純増目標 12人'));
    expect(shareText, contains('予定選挙 3件'));
    expect(shareText, contains('公認内定期限 2026/09'));
    expect(shareText, contains('立憲参考 83人'));
    expect(shareText, contains('地力差 立憲+38'));
    expect(shareText, contains('都道府県議 9 / 市区町村議 36'));
    expect(
        shareText, contains('https://example.com/public/local-election-700'));
  });

  test('buildPrefectureKpiXShareIntentUri separates prefecture body and URL',
      () {
    const plan = LocalElectionPrefecturePlan(
      prefecture: '香川県',
      region: '四国',
      additionalSeatTarget: 5,
      incumbentRetentionTarget: 23,
      focusMunicipalityCount: 9,
      newCandidateTarget: 7,
      endorsementDeadlineMonth: '2026-08',
      closeRaceSupportRounds: 4,
      currentMembers: 23,
      scheduledElectionCount: 2,
      cdpLocalMembers: 20,
      endorsementConfirmed: true,
    );

    final uri = service.buildPrefectureKpiXShareIntentUri(
      plan: plan,
      publicUrl:
          'https://example.com/public/local-election-700?prefecture=kagawa',
    );

    expect(
      '${uri.scheme}://${uri.host}${uri.path}',
      'https://x.com/intent/tweet',
    );
    expect(
      uri.queryParameters['url'],
      'https://example.com/public/local-election-700?prefecture=kagawa',
    );
    expect(uri.queryParameters['text'], contains('香川県 県連KPI'));
    expect(uri.queryParameters['text'], contains('公認内定済み'));
    expect(
      uri.queryParameters['text'],
      isNot(contains('https://example.com/public/local-election-700')),
    );
  });

  test('公開ノートに自民参考値と公認予定候補が載る (共有面の欠落防止)', () {
    final plan = buildPlan();
    final draft = service.buildPlanDashboardDraft(
      plan: plan,
      snapshot: buildSnapshot(),
      publicDashboardUrl: 'https://example.com/public/local-election-700',
    );

    // 全国サマリー: 立憲だけでなく自民と公認予定候補も出す。
    expect(draft.content, contains('自民地方議員参考合計: 474人'));
    expect(
      draft.content,
      contains('公認予定候補: $dpjOfficialEndorsementTotal件'),
    );
    expect(
      draft.content,
      contains('$dpjOfficialEndorsementPrefectureCount/47都道府県に掲載'),
    );
    // 県別行: 自民参考と地力差 (ラベルは自民であって立憲ではない)。
    expect(draft.content, contains('自民参考362人'));
    expect(draft.content, contains('自民+319'));
    // metadata にも機械可読で載る。
    expect(draft.metadata['totalLdpLocalMembers'], 474);
    expect(
      draft.metadata['officialEndorsementTotal'],
      dpjOfficialEndorsementTotal,
    );
    expect(
      draft.metadata['officialEndorsementAsOf'],
      dpjOfficialEndorsementSourceAsOf,
    );
    expect(
      draft.metadata['firstEndorsementTotal'],
      dpjOfficialEndorsementTotal,
    );
    final prefectures = draft.metadata['prefectures'] as List<dynamic>;
    final tokyo =
        Map<String, dynamic>.from(prefectures.first as Map<dynamic, dynamic>);
    expect(tokyo['ldpLocalMembers'], 362);
    expect(tokyo['ldpMemberGap'], 319);
  });

  test('地方選の共有本文とmetadataは空のEdgeで同じfallbackを使う', () {
    final snapshot = buildSnapshot();
    final draft = service.buildDraft(
      snapshot: snapshot,
      members: snapshot.members,
    );
    final endorsements =
        draft.metadata['officialEndorsements'] as Map<String, dynamic>;

    expect(snapshot.electionIntelligence.selectedMode.wireName, 'local');
    expect(snapshot.electionIntelligence.officialEndorsements.hasData, isFalse);
    expect(draft.content, contains('公認予定候補: $dpjOfficialEndorsementTotal件'));
    expect(endorsements['totalCount'], dpjOfficialEndorsementTotal);
    expect(endorsements['sourceAsOf'], dpjOfficialEndorsementSourceAsOf);
    expect(draft.metadata['fetchedAt'], snapshot.fetchedAt.toIso8601String());
    expect(
        draft.metadata['snapshotDate'],
        snapshot.fetchedAt
            .toLocal()
            .toIso8601String()
            .substring(0, 10)
            .replaceAll('-', '/'));
  });

  test('衆院選と参院選のmetadataは空・非空の生値を維持する', () {
    for (final mode in <String>[
      'house_of_representatives',
      'house_of_councillors',
    ]) {
      for (final hasRawData in <bool>[false, true]) {
        final json = buildSnapshotWithLiveIntelligence().toJson();
        final intelligence = Map<String, dynamic>.from(
          json['electionIntelligence'] as Map<String, dynamic>,
        );
        intelligence['selectedMode'] = mode;
        if (!hasRawData) {
          intelligence['officialEndorsements'] = <String, dynamic>{};
        }
        json['electionIntelligence'] = intelligence;
        final snapshot = LocalElectionRealitySnapshot.fromJson(json);
        final draft = service.buildDraft(
          snapshot: snapshot,
          members: snapshot.members,
        );

        expect(draft.metadata['electionMode'], mode);
        expect(
          draft.metadata['officialEndorsements'],
          snapshot.electionIntelligence.officialEndorsements.toJson(),
        );
        expect(
          (draft.metadata['officialEndorsements']
              as Map<String, dynamic>)['totalCount'],
          hasRawData ? 220 : 0,
        );
        expect(
            draft.metadata['fetchedAt'], snapshot.fetchedAt.toIso8601String());
      }
    }
  });

  test('古いEdgeに対して共有本文と全件metadataは同一の公式PDFを採用する', () {
    final snapshot = buildSnapshotWithLiveIntelligence(asOf: '2026-10-21');
    final plan = buildPlan();
    final memo =
        service.buildDraft(snapshot: snapshot, members: snapshot.members);
    final planMemo = service.buildPlanDashboardDraft(
      plan: plan,
      snapshot: snapshot,
      publicDashboardUrl: 'https://example.org/plan',
    );
    final expected =
        const OfficialEndorsementRepository().fallbackSnapshot.toJson();
    expect(memo.metadata['officialEndorsements'], expected);
    expect(planMemo.metadata['officialEndorsements'], expected);
    expect(planMemo.metadata['firstEndorsementTotal'], expected['totalCount']);
    expect(memo.content, contains('公認予定候補: ${expected['totalCount']}件'));
    final share =
        service.buildPlanDashboardXShareBody(plan: plan, snapshot: snapshot);
    expect(share, contains('公認予定候補 ${expected['totalCount']}件'));
  });

  testWidgets('同梱値と異なる推薦数を画面の脚注・共有本文・メタデータに反映する', (tester) async {
    const liveRecommendations = dpjOfficialRecommendationEntryCount + 1;
    final snapshot = buildSnapshotWithLiveIntelligence(
      recommendationCount: liveRecommendations,
    );
    final selected = const OfficialEndorsementRepository().resolve(
      snapshot.electionIntelligence,
    );
    await tester.pumpWidget(
      MaterialApp(home: OfficialEndorsementScopeNote(snapshot: selected)),
    );
    expect(
      find.textContaining('推薦$liveRecommendations件は公認の集計から除いて'),
      findsOneWidget,
    );
    final draft = service.buildPlanDashboardDraft(
      plan: buildPlan(),
      snapshot: snapshot,
      publicDashboardUrl: 'https://example.com/public/local-election-700',
    );
    final snapshotDraft = service.buildDraft(
      snapshot: snapshot,
      members: snapshot.members,
      plan: buildPlan(),
    );

    for (final memo in [draft, snapshotDraft]) {
      expect(memo.content, contains('推薦$liveRecommendations件を除く'));
      final endorsements =
          memo.metadata['officialEndorsements'] as Map<String, dynamic>;
      expect(endorsements['recommendationCount'], liveRecommendations);
    }

    expect(draft.content, contains('公認予定候補: 220件'));
    expect(draft.content, contains('1/47都道府県に掲載'));
    expect(draft.metadata['officialEndorsementTotal'], 220);
    expect(draft.metadata['officialEndorsementAsOf'],
        dpjOfficialEndorsementSourceAsOf);
    expect(snapshotDraft.content, contains('公認予定候補: 220件'));
    final share = service.buildPlanDashboardXShareBody(
      plan: buildPlan(),
      snapshot: snapshot,
    );
    expect(share, contains('公認予定候補 220件'));
    expect(share, contains('推薦$liveRecommendations件を除く'));
    expect(snapshotDraft.metadata['electionMode'], 'local');
    expect(snapshotDraft.metadata['partyGoals'], hasLength(1));
    expect(
      (snapshotDraft.metadata['officialEndorsements']
          as Map<String, dynamic>)['totalCount'],
      220,
    );
  });

  testWidgets('選択済み公認の出典確認日をcardと共有3経路で揃える', (tester) async {
    for (final entry in [
      (buildSnapshot(), '出典確認日: 2026/12/12'),
      (buildSnapshotWithLiveIntelligence(), '出典確認日: 未記録'),
    ]) {
      final snapshot = entry.$1;
      final selected = const OfficialEndorsementRepository().resolve(
        snapshot.electionIntelligence,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OfficialEndorsementSummaryCard(
                snapshot: selected,
                onOpenSource: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text(entry.$2), findsOneWidget);
      final memo = service.buildDraft(
        snapshot: snapshot,
        members: snapshot.members,
      );
      final planMemo = service.buildPlanDashboardDraft(
        plan: buildPlan(),
        snapshot: snapshot,
        publicDashboardUrl: 'https://example.com/plan',
      );
      final xBody = service.buildPlanDashboardXShareBody(
        plan: buildPlan(),
        snapshot: snapshot,
      );
      for (final content in [memo.content, planMemo.content, xBody]) {
        expect(content, contains(entry.$2));
        if (entry.$2.endsWith('未記録')) {
          expect(content, isNot(contains('出典確認日: 2026/12/12')));
        }
      }
      // Keep the selected source and unrelated page-fetch date unchanged.
      expect(memo.metadata['officialEndorsements'], selected.toJson());
      expect(planMemo.metadata['officialEndorsements'], selected.toJson());
      expect(memo.metadata['fetchedAt'], snapshot.fetchedAt.toIso8601String());
    }
  });

  testWidgets('代表cardは発表日と出典確認日を分け未知の元投稿を確認済にしない', (tester) async {
    const unknownPost = KokuminRepresentativeAnnouncement(
      publishedOn: '2026-11-09',
      incumbentCount: 420,
      newcomerNominationCount: 243,
      nationwideMemberTarget: 700,
      originalPostUrl: 'https://x.com/tamakiyuichiro/status/unknown',
      officialSiteUrl: 'https://tamakinet.jp/',
    );
    for (final entry in [
      (kokuminRepresentativeAnnouncement20261109, '出典確認日: 2026/11/12'),
      (unknownPost, '出典確認日: 未記録'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KokuminRepresentativeAnnouncementCard(
                announcement: entry.$1,
                onOpenSource: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('党代表発表（2026/11/09）'), findsOneWidget);
      expect(find.text(entry.$2), findsOneWidget);
      if (entry.$2.endsWith('未記録')) {
        expect(find.text('出典確認日: 2026/11/12'), findsNothing);
      }
    }
  });

  testWidgets('2026-11-22代表cardは現職421人・新人元職292人・空白県解消と出典確認日を表示する', (
    tester,
  ) async {
    const unknownLatestPost = KokuminRepresentativeAnnouncement(
      publishedOn: '2026-11-22',
      incumbentCount: 421,
      newcomerNominationCount: 292,
      nominationMetricLabel: '新人・元職',
      nationwideMemberTarget: 700,
      originalPostUrl: 'https://x.com/tamakiyuichiro/status/unknown',
      officialSiteUrl: 'https://tamakinet.jp/',
      milestoneSummary: '空白県解消・47都道府県達成（鳥取市議選 村尾まさひこ候補 当確）',
      milestonePostUrl:
          'https://x.com/tamakiyuichiro/status/2124504534995341736',
    );
    final openedUrls = <String>[];
    for (final testCase in <({
      KokuminRepresentativeAnnouncement announcement,
      String expectedLabel,
    })>[
      (
        announcement: kokuminRepresentativeAnnouncement20261122,
        expectedLabel: '出典確認日: 2026/11/22',
      ),
      (
        announcement: unknownLatestPost,
        expectedLabel: '出典確認日: 未記録',
      ),
    ]) {
      openedUrls.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KokuminRepresentativeAnnouncementCard(
                announcement: testCase.announcement,
                onOpenSource: openedUrls.add,
              ),
            ),
          ),
        ),
      );
      expect(find.text('党代表発表（2026/11/22）'), findsOneWidget);
      expect(find.text('現職 421人'), findsOneWidget);
      expect(find.text('新人・元職 292人'), findsOneWidget);
      expect(
        find.text('空白県解消・47都道府県達成（鳥取市議選 村尾まさひこ候補 当確）'),
        findsOneWidget,
      );
      expect(find.text(testCase.expectedLabel), findsOneWidget);
      expect(find.text('空白県解消の元投稿を開く'), findsOneWidget);
      if (testCase.expectedLabel.endsWith('未記録')) {
        expect(find.text('出典確認日: 2026/11/22'), findsNothing);
      } else {
        await tester.tap(find.text('空白県解消の元投稿を開く'));
        expect(openedUrls, <String>[
          'https://x.com/tamakiyuichiro/status/2124504534995341736',
        ]);
      }
    }
  });

  test('地力差ラベルは比較相手の党名を取り違えない', () {
    final plan = buildPlan();
    final draft = service.buildPlanDashboardDraft(
      plan: plan,
      snapshot: buildSnapshot(),
      publicDashboardUrl: 'https://example.com/public/local-election-700',
    );
    // 自民の差分行に立憲ラベルが混入しない (汎用ヘルパの党名直書き対策)。
    expect(draft.content, isNot(contains('自民参考362人(立憲')));
  });

  test('buildPlanDashboardDraft creates a public note for all prefecture KPIs',
      () {
    final plan = buildPlan();
    final snapshot = buildSnapshot();
    final draft = service.buildPlanDashboardDraft(
      plan: plan,
      snapshot: snapshot,
      publicDashboardUrl: 'https://example.com/public/local-election-700',
    );

    expect(draft.noteId, greaterThan(0));
    expect(draft.title, contains('統一地方選700 県連KPI一覧'));
    expect(draft.content, contains('公開ダッシュボード:'));
    expect(draft.content, contains('全県連KPI'));
    expect(draft.content, contains('東京都(関東)'));
    expect(draft.content, contains('KGI55人'));
    expect(draft.content, contains('CSF/KPI'));
    expect(draft.content, contains('確認済み候補者6人'));
    expect(draft.content, contains('県連代表川合孝典'));
    expect(draft.content, contains('幹事長石黒たつお'));
    expect(draft.content, contains('純増12人'));
    expect(draft.content, contains('立憲参考83人'));
    expect(draft.content, contains('月次KPI'));
    expect(
      draft.metadata['type'],
      LocalElectionShareService.planDashboardMetadataType,
    );
    expect(draft.metadata['prefectures'], isA<List<dynamic>>());
    final prefectures = draft.metadata['prefectures'] as List<dynamic>;
    final tokyoMetadata =
        Map<String, dynamic>.from(prefectures.first as Map<dynamic, dynamic>);
    expect(tokyoMetadata['kgiTargetLocalMembers'], 55);
    expect(tokyoMetadata['csfKpis'], isA<List<dynamic>>());
    expect(tokyoMetadata['prefectureChairName'], '川合孝典');
  });

  test('buildPlanDashboardXShareIntentUri shares one public note link', () {
    final plan = buildPlan();
    final uri = service.buildPlanDashboardXShareIntentUri(
      plan: plan,
      publicUrl: 'https://example.com/public-memo?id=700',
    );

    expect(
      '${uri.scheme}://${uri.host}${uri.path}',
      'https://x.com/intent/tweet',
    );
    expect(
        uri.queryParameters['url'], 'https://example.com/public-memo?id=700');
    expect(uri.queryParameters['text'], contains('全2県連'));
    expect(uri.queryParameters['text'], contains('KGI'));
    expect(uri.queryParameters['text'], contains('CSF'));
    expect(uri.queryParameters['text'], contains('現職 333人'));
    expect(
      uri.queryParameters['text'],
      contains('次回統一地方選(2027/04/11目安)まであと354日'),
    );
    expect(
      uri.queryParameters['text'],
      isNot(contains('https://example.com/public-memo?id=700')),
    );
  });

  test('buildUpcomingElectionsThread scopes results to the selected weekend',
      () {
    final snapshot = buildWeekendSnapshot();

    final tweets = service.buildUpcomingElectionsThread(
      snapshot: snapshot,
      weekendSaturday: DateTime(2026, 4, 18),
    );

    expect(tweets, isNotEmpty);
    expect(tweets.first, contains('4/18(土)〜4/19(日)'));
    expect(tweets.first, contains('Second Weekend Assembly Race'));
    expect(tweets.first, isNot(contains('This Weekend Mayor Race')));
    expect(tweets.first, isNot(contains('Third Weekend Safe Race')));
    expect(
      tweets.last,
      contains('次回統一地方選(2027/04/11目安)まであと368日'),
    );
  });

  test(
      'buildUpcomingElectionsThread includes staffed races with candidate names',
      () {
    final snapshot = buildWeekendSnapshot();

    final tweets = service.buildUpcomingElectionsThread(
      snapshot: snapshot,
      weekendSaturday: DateTime(2026, 4, 25),
    );

    expect(tweets, isNotEmpty);
    expect(tweets.first, contains('Third Weekend Safe Race'));
    expect(tweets.first, contains('Sample Candidate'));
  });

  test('nextWeekends includes the current weekend on Sunday', () {
    final weekends = LocalElectionRealitySnapshot.nextWeekends(
      count: 3,
      now: DateTime(2026, 4, 12),
    );

    expect(weekends, hasLength(3));
    expect(weekends[0], DateTime(2026, 4, 11));
    expect(weekends[1], DateTime(2026, 4, 18));
    expect(weekends[2], DateTime(2026, 4, 25));
  });

  test('unified election 2027 provisional dates stay statute-consistent', () {
    final firstVote =
        LocalElectionShareService.nextUnifiedLocalElectionFirstHalfTargetDate;
    final firstAnnouncement = LocalElectionShareService
        .nextUnifiedLocalElectionFirstHalfAnnouncementDate;
    final secondVote =
        LocalElectionShareService.nextUnifiedLocalElectionSecondHalfTargetDate;
    final secondAnnouncement = LocalElectionShareService
        .nextUnifiedLocalElectionSecondHalfAnnouncementDate;

    // 投票日は日曜、第二次は第一次の2週間後。
    expect(firstVote.weekday, DateTime.sunday);
    expect(secondVote.weekday, DateTime.sunday);
    expect(secondVote.difference(firstVote).inDays, 14);
    // 告示日数ルール: 前半=知事選17日前 / 後半=市区議・市区長7日前 (2023実績と同じ)。
    expect(firstVote.difference(firstAnnouncement).inDays, 17);
    expect(secondVote.difference(secondAnnouncement).inDays, 7);
  });

  test(
    'buildDraft places roster diff between basic indicators and AI summary when previousMemo is provided',
    () {
      final snapshot = buildSnapshot();
      final prevMemo = PublicMemo(
        id: 50,
        noteId: 500,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/21',
        content: '',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260321',
          'snapshotDate': '2026/03/21',
          'activePrefectureCount': 1,
          'missingPrefectures': <String>[],
          'rosterSnapshot': <Map<String, dynamic>>[
            <String, dynamic>{
              'prefecture': '東京都',
              'detailUrl': 'https://example.com/member/a',
              'assemblyLabel': '区議会',
              'constituency': '千代田区',
              'municipality': '千代田区',
              'name': '東京サンプル',
              'kana': 'とうきょうさんぷる',
              'electionCountLabel': '2期',
            },
          ],
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 21),
        createdAt: DateTime.utc(2026, 3, 21),
        updatedAt: DateTime.utc(2026, 3, 21),
      );

      final draftWithDiff = service.buildDraft(
        snapshot: snapshot,
        members: snapshot.members,
        previousMemo: prevMemo,
      );
      final idxBasic = draftWithDiff.content.indexOf('現職名簿件数:');
      final idxDiff = draftWithDiff.content.indexOf('最新の増加履歴（2026年3月28日）');
      final idxAi = draftWithDiff.content.indexOf('AI要約');
      expect(idxBasic, greaterThan(0));
      expect(idxDiff, greaterThan(idxBasic));
      expect(idxAi, greaterThan(idxDiff));
      expect(draftWithDiff.content, contains('1 → 2：+1（追加1人・名簿掲載なし0人）'));
      expect(draftWithDiff.content, contains('・香川サンプル（香川県・高松市・市議会・1期）'));

      final rosterSnapshot =
          draftWithDiff.metadata['rosterSnapshot'] as List<dynamic>;
      expect(rosterSnapshot, hasLength(2));
      final prevComparison =
          draftWithDiff.metadata['previousComparison'] as Map<String, dynamic>;
      expect(prevComparison['previousDateLabel'], '2026/03/21');
      expect(prevComparison['addedCount'], 1);

      final draftWithoutPrev = service.buildDraft(
        snapshot: snapshot,
        members: snapshot.members,
      );
      expect(draftWithoutPrev.content, isNot(contains('最新の増加履歴')));
      expect(
        draftWithoutPrev.metadata.containsKey('previousComparison'),
        isFalse,
      );
      expect(
        draftWithoutPrev.metadata['rosterSnapshot'] as List<dynamic>,
        hasLength(2),
      );
    },
  );

  test(
    'publishSnapshot loads previous memo, includes diff, and warms buildXPostLongText cache',
    () async {
      final snapshot = buildSnapshot();
      final prevMemo = PublicMemo(
        id: 51,
        noteId: 501,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/21',
        content: '',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260321',
          'snapshotDate': '2026/03/21',
          'rosterSnapshot': <Map<String, dynamic>>[
            <String, dynamic>{
              'prefecture': '東京都',
              'detailUrl': 'https://example.com/member/a',
              'assemblyLabel': '区議会',
              'constituency': '千代田区',
              'municipality': '千代田区',
              'name': '東京サンプル',
              'kana': 'とうきょうさんぷる',
              'electionCountLabel': '2期',
            },
          ],
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 21),
        createdAt: DateTime.utc(2026, 3, 21),
        updatedAt: DateTime.utc(2026, 3, 21),
      );

      var loadCalls = 0;
      String? publishedContent;
      final authShareService = LocalElectionShareService(
        _FakeSupabaseClient(),
        loadPreviousMemo: ({
          required String userId,
          required int currentNoteId,
          required String currentSnapshotDate,
        }) async {
          loadCalls++;
          expect(userId, 'user-a');
          expect(currentSnapshotDate, '2026/03/28');
          return prevMemo;
        },
        publishMemo: ({
          required int noteId,
          required String userId,
          required String title,
          String? content,
          String? category,
          Map<String, dynamic> metadata = const <String, dynamic>{},
        }) async {
          publishedContent = content;
          return PublicMemo(
            id: 99,
            noteId: noteId,
            userId: userId,
            title: title,
            content: content,
            category: category,
            metadata: metadata,
            likeCount: 0,
            viewCount: 0,
            isPublic: true,
            publishedAt: DateTime.utc(2026, 3, 28),
            createdAt: DateTime.utc(2026, 3, 28),
            updatedAt: DateTime.utc(2026, 3, 28),
          );
        },
      );

      final published = await authShareService.publishSnapshot(
        snapshot: snapshot,
        members: snapshot.members,
      );
      expect(published?.id, 99);
      expect(loadCalls, 1);
      expect(publishedContent, contains('最新の増加履歴（2026年3月28日）'));
      expect(publishedContent, contains('・香川サンプル（香川県・高松市・市議会・1期）'));

      final xPost = authShareService.buildXPostLongText(
        snapshot: snapshot,
        members: snapshot.members,
        publicUrl: 'https://example.com/public-memo?id=99',
      );
      expect(xPost, contains('最新の増加履歴（2026年3月28日）'));
      expect(xPost, contains('・香川サンプル（香川県・高松市・市議会・1期）'));

      final cachedTallyPosts =
          authShareService.buildTallyXThread(snapshot: snapshot);
      expect(cachedTallyPosts, hasLength(5));
      expect(
        cachedTallyPosts.first,
        contains('前回（2026/03/21）比: 1 → 2（+1 / 追加1人・名簿掲載なし0人）'),
      );
      expect(cachedTallyPosts[2], contains('最新の増加履歴（2026年3月28日）'));
      expect(cachedTallyPosts[3], contains('県連別地方議員数・集計詳細'));
    },
  );

  test(
    'buildTallyXThread includes previous-snapshot diff summary in post 0 and full diff before roster',
    () {
      final snapshot = buildSnapshot();
      final prevMemo = PublicMemo(
        id: 51,
        noteId: 501,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/21',
        content: '',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260321',
          'snapshotDate': '2026/03/21',
          'rosterSnapshot': <Map<String, dynamic>>[
            <String, dynamic>{
              'prefecture': '東京都',
              'detailUrl': 'https://example.com/member/a',
              'assemblyLabel': '区議会',
              'constituency': '千代田区',
              'municipality': '千代田区',
              'name': '東京サンプル',
              'kana': 'とうきょうさんぷる',
              'electionCountLabel': '2期',
            },
          ],
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 21),
        createdAt: DateTime.utc(2026, 3, 21),
        updatedAt: DateTime.utc(2026, 3, 21),
      );

      final posts = service.buildTallyXThread(
        snapshot: snapshot,
        previousMemo: prevMemo,
      );

      expect(posts, hasLength(5));
      expect(posts.first, contains('次回統一地方選(2027/04/11目安)まであと'));
      expect(posts.first, contains('公認予定候補（公認のみ）:'));
      expect(posts.first, contains('候補者・予定候補者: 532人'));
      expect(
        posts.first,
        contains('前回（2026/03/21）比: 1 → 2（+1 / 追加1人・名簿掲載なし0人）'),
      );
      expect(
        LocalElectionShareService.xWeightedLength(posts.first),
        lessThanOrEqualTo(4000),
      );
      expect(
        posts[1],
        'この集計の元データは、無料アプリ「自分株式会社」で公開しています。'
        '議員名・自治体名で検索でき、他党との人数比較や公認予定候補の最新状況も確認できます。'
        '投稿の集計よりアプリのほうが更新が早いです。\n'
        '▶ https://my-web-app-b67f4.web.app/local-election-700',
      );
      expect(posts[2], contains('最新の増加履歴（2026年3月28日）'));
      expect(posts[2], contains('1 → 2：+1（追加1人・名簿掲載なし0人）'));
      expect(posts[2], contains('・香川サンプル（香川県・高松市・市議会・1期）'));
      expect(posts[2], contains('※保存名簿の比較による増減です。'));
      expect(posts[3], contains('県連別地方議員数・集計詳細'));
      expect(posts[3], contains('全都道府県内訳'));
      expect(posts[4], startsWith('◽️ 国民民主党'));
      expect(posts[4], contains('東京サンプル'));
      expect(posts[4], contains('香川サンプル'));

      final emptyMembersSnapshot = LocalElectionRealitySnapshot.fromJson({
        ...snapshot.toJson(),
        'members': <Map<String, Object?>>[],
      });
      final emptyPosts = service.buildTallyXThread(
        snapshot: emptyMembersSnapshot,
        previousMemo: prevMemo,
      );
      expect(emptyPosts, hasLength(3));
      expect(emptyPosts.first, isNot(contains('前回')));
      expect(emptyPosts[2], contains('県連別地方議員数・集計詳細'));
    },
  );

  test(
    'buildTallyXThreadPosts includes countdown, endorsements, plan benchmarks, and all 47 prefectures',
    () {
      final snapshot = buildSnapshot();
      final plan = buildPlan();
      final posts = service.buildTallyXThreadPosts(
        snapshot: snapshot,
        plan: plan,
      );

      expect(posts.first.label, '集計本文');
      expect(posts.first.text, contains('次回統一地方選(2027/04/11目安)まであと'));
      expect(posts.first.text, contains('公認予定候補（公認のみ）:'));
      expect(posts.first.text, contains('候補者・予定候補者: 532人'));
      expect(
        LocalElectionShareService.xWeightedLength(posts.first.text),
        lessThanOrEqualTo(4000),
      );

      final breakdown = posts.where((p) => p.label == '県連別地方議員数').toList();
      expect(breakdown, hasLength(1));
      expect(
        LocalElectionShareService.xWeightedLength(breakdown.first.text),
        lessThanOrEqualTo(4000),
      );
      expect(breakdown.first.text, contains('県連別地方議員数・集計詳細（2026/03/28）'));
      expect(breakdown.first.text, contains('議員在籍県数: 3県'));
      expect(breakdown.first.text, contains('公認予定候補（公認のみ）:'));
      expect(breakdown.first.text, contains('候補者・予定候補者: 532人'));
      expect(breakdown.first.text, contains('2026/12/11現在'));
      expect(breakdown.first.text, contains('出典確認日:'));
      expect(breakdown.first.text, contains('自民地方議員参考合計:'));
      expect(breakdown.first.text, contains('東京都 地方議員 43人 立憲参考 83人'));
      expect(breakdown.first.text, contains('全都道府県内訳'));
      expect(breakdown.first.text, contains('北海道'));
      expect(breakdown.first.text, contains('沖縄県'));
    },
  );

  test(
    'buildTallyXThread splits a large previous-snapshot diff into bounded chunks without losing members',
    () {
      final base = buildSnapshot();
      final addedMembers = List.generate(
        80,
        (index) => <String, dynamic>{
          'prefecture': '東京都',
          'sourceUrl': 'https://example.com/tokyo',
          'detailUrl': 'https://example.com/member/new-$index',
          'name': '追加議員${index.toString().padLeft(3, '0')}',
          'kana': 'ついかぎいん',
          'constituency': 'サンプル市',
          'municipality': 'サンプル市',
          'assemblyLabel': 'サンプル市議会議員',
          'assemblyCategory': 'municipal',
          'electionCountLabel': '当選1回',
        },
      );
      final snapshot = LocalElectionRealitySnapshot.fromJson({
        ...base.toJson(),
        'members': [
          base.members.first.toJson(),
          ...addedMembers,
        ],
      });
      final prevMemo = PublicMemo(
        id: 52,
        noteId: 502,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/21',
        content: '',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260321',
          'snapshotDate': '2026/03/21',
          'rosterSnapshot': <Map<String, dynamic>>[
            <String, dynamic>{
              'prefecture': '東京都',
              'detailUrl': 'https://example.com/member/a',
              'assemblyLabel': '区議会',
              'constituency': '千代田区',
              'municipality': '千代田区',
              'name': '東京サンプル',
              'kana': 'とうきょうさんぷる',
              'electionCountLabel': '2期',
            },
          ],
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 21),
        createdAt: DateTime.utc(2026, 3, 21),
        updatedAt: DateTime.utc(2026, 3, 21),
      );

      final posts = service.buildTallyXThreadPosts(
        snapshot: snapshot,
        previousMemo: prevMemo,
      );
      final diffPosts = posts
          .where((post) => post.label.startsWith('前回からの差分'))
          .map((post) => post.text)
          .toList();

      expect(diffPosts.length, greaterThan(1));
      for (final post in diffPosts) {
        expect(
          LocalElectionShareService.xWeightedLength(post),
          lessThanOrEqualTo(4000),
        );
      }
      final joinedDiff = diffPosts.join('\n');
      for (var i = 0; i < 80; i++) {
        expect(joinedDiff, contains('追加議員${i.toString().padLeft(3, '0')}'));
      }
    },
  );

  testWidgets(
    'tally composer shows and copies previous-snapshot diff before roster',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final messenger = tester.binding.defaultBinaryMessenger;
      String? clipboard;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final snapshot = buildSnapshot();
      final prevMemo = PublicMemo(
        id: 51,
        noteId: 501,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/21',
        content: '',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260321',
          'snapshotDate': '2026/03/21',
          'rosterSnapshot': <Map<String, dynamic>>[
            <String, dynamic>{
              'prefecture': '東京都',
              'detailUrl': 'https://example.com/member/a',
              'assemblyLabel': '区議会',
              'constituency': '千代田区',
              'municipality': '千代田区',
              'name': '東京サンプル',
              'kana': 'とうきょうさんぷる',
              'electionCountLabel': '2期',
            },
          ],
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 21),
        createdAt: DateTime.utc(2026, 3, 21),
        updatedAt: DateTime.utc(2026, 3, 21),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElectionXPostComposerDialog(
              snapshot: snapshot,
              shareService: service,
              previousMemo: prevMemo,
              isTally: true,
            ),
          ),
        ),
      );

      expect(find.text('集計本文'), findsOneWidget);
      expect(find.text('最初の返信・アプリ案内'), findsOneWidget);
      expect(find.text('前回からの差分'), findsOneWidget);

      final copyDiff = find.byTooltip('コピー').at(2);
      await tester.ensureVisible(copyDiff);
      await tester.tap(copyDiff);
      await tester.pumpAndSettle();

      expect(
        clipboard,
        service.buildTallyXThread(
          snapshot: snapshot,
          previousMemo: prevMemo,
        )[2],
      );

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('県連別地方議員数'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('名簿 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'buildTallyXThreadPosts and buildDraft order prefectures and roster north-to-south by prefecture ID',
    () {
      final base = buildSnapshot();
      final snapshot = LocalElectionRealitySnapshot.fromJson({
        ...base.toJson(),
        'prefectures': <Map<String, dynamic>>[
          <String, dynamic>{
            'prefecture': '沖縄県',
            'sourceUrl': 'https://example.com/okinawa',
            'currentMembers': 2,
            'prefecturalAssemblyMembers': 0,
            'municipalAssemblyMembers': 2,
          },
          <String, dynamic>{
            'prefecture': '東京都',
            'sourceUrl': 'https://example.com/tokyo',
            'currentMembers': 49,
            'prefecturalAssemblyMembers': 9,
            'municipalAssemblyMembers': 40,
          },
          <String, dynamic>{
            'prefecture': '三重県',
            'sourceUrl': 'https://example.com/mie',
            'currentMembers': 8,
            'prefecturalAssemblyMembers': 2,
            'municipalAssemblyMembers': 6,
          },
          <String, dynamic>{
            'prefecture': '北海道',
            'sourceUrl': 'https://example.com/hokkaido',
            'currentMembers': 5,
            'prefecturalAssemblyMembers': 1,
            'municipalAssemblyMembers': 4,
          },
        ],
        'members': <Map<String, dynamic>>[
          <String, dynamic>{
            'prefecture': '沖縄県',
            'name': '沖縄サンプル',
            'municipality': '那覇市',
            'assemblyLabel': '市議会',
            'electionCountLabel': '1期',
          },
          <String, dynamic>{
            'prefecture': '三重県',
            'name': '三重サンプル',
            'municipality': '津市',
            'assemblyLabel': '市議会',
            'electionCountLabel': '1期',
          },
          <String, dynamic>{
            'prefecture': '東京都',
            'name': '東京サンプル',
            'municipality': '千代田区',
            'assemblyLabel': '区議会',
            'electionCountLabel': '2期',
          },
          <String, dynamic>{
            'prefecture': '北海道',
            'name': '北海道サンプル',
            'municipality': '札幌市',
            'assemblyLabel': '市議会',
            'electionCountLabel': '1期',
          },
        ],
      });

      final posts = service.buildTallyXThreadPosts(snapshot: snapshot);
      final breakdownText =
          posts.firstWhere((p) => p.label.startsWith('県連別地方議員数')).text;
      final breakdownSection = breakdownText.substring(
        breakdownText.indexOf('全都道府県内訳'),
      );
      expect(
        breakdownSection.indexOf('北海道 地方議員'),
        lessThan(breakdownSection.indexOf('青森県 地方議員')),
      );
      expect(
        breakdownSection.indexOf('青森県 地方議員'),
        lessThan(breakdownSection.indexOf('東京都 地方議員')),
      );
      expect(
        breakdownSection.indexOf('東京都 地方議員'),
        lessThan(breakdownSection.indexOf('三重県 地方議員')),
      );
      expect(
        breakdownSection.indexOf('三重県 地方議員'),
        lessThan(breakdownSection.indexOf('香川県 地方議員')),
      );
      expect(
        breakdownSection.indexOf('香川県 地方議員'),
        lessThan(breakdownSection.indexOf('沖縄県 地方議員')),
      );

      final rosterText = posts
          .where((p) => p.label.startsWith('名簿'))
          .map((p) => p.text)
          .join('\n');
      expect(
        rosterText.indexOf('国民民主党 北海道 現職地方議員'),
        lessThan(rosterText.indexOf('国民民主党 東京都 現職地方議員')),
      );
      expect(
        rosterText.indexOf('国民民主党 東京都 現職地方議員'),
        lessThan(rosterText.indexOf('国民民主党 三重県 現職地方議員')),
      );
      expect(
        rosterText.indexOf('国民民主党 三重県 現職地方議員'),
        lessThan(rosterText.indexOf('国民民主党 沖縄県 現職地方議員')),
      );

      final draft = service.buildDraft(
        snapshot: snapshot,
        members: snapshot.members,
      );
      final draftPrefsSection = draft.content.substring(
        draft.content.indexOf('全都道府県内訳'),
        draft.content.indexOf('現職地方議員名簿'),
      );
      expect(
        draftPrefsSection.indexOf('北海道 地方議員'),
        lessThan(draftPrefsSection.indexOf('東京都 地方議員')),
      );
      expect(
        draftPrefsSection.indexOf('東京都 地方議員'),
        lessThan(draftPrefsSection.indexOf('三重県 地方議員')),
      );
      expect(
        draftPrefsSection.indexOf('三重県 地方議員'),
        lessThan(draftPrefsSection.indexOf('沖縄県 地方議員')),
      );
      final draftRosterSection = draft.content.substring(
        draft.content.indexOf('現職地方議員名簿'),
      );
      expect(
        draftRosterSection.indexOf('国民民主党北海道現職地方議員'),
        lessThan(draftRosterSection.indexOf('国民民主党東京都現職地方議員')),
      );
      expect(
        draftRosterSection.indexOf('国民民主党東京都現職地方議員'),
        lessThan(draftRosterSection.indexOf('国民民主党三重県現職地方議員')),
      );
      expect(
        draftRosterSection.indexOf('国民民主党三重県現職地方議員'),
        lessThan(draftRosterSection.indexOf('国民民主党沖縄県現職地方議員')),
      );
    },
  );

  test(
    'buildDraft and buildTallyXThreadPosts include full roster history from v1 snapshots and split large history chunks',
    () {
      final base = buildSnapshot();
      final snapshot = LocalElectionRealitySnapshot.fromJson({
        ...base.toJson(),
        'fetchedAt': '2026-12-03T09:00:00.000Z',
        'officialCurrentLocalMembers': 4,
        'actualNetIncreaseRequired': 696,
        'members': <Map<String, dynamic>>[
          <String, dynamic>{
            'prefecture': '北海道',
            'name': '北海道 太郎',
            'municipality': '札幌市',
            'assemblyLabel': '市議会',
            'electionCountLabel': '1期',
          },
          <String, dynamic>{
            'prefecture': '東京都',
            'name': '東京 サンプル',
            'municipality': '千代田区',
            'assemblyLabel': '区議会',
            'electionCountLabel': '2期',
          },
          <String, dynamic>{
            'prefecture': '愛知県',
            'name': '愛知 二郎',
            'municipality': '名古屋市',
            'assemblyLabel': '市議会',
            'electionCountLabel': '1期',
          },
          <String, dynamic>{
            'prefecture': '沖縄県',
            'name': '沖縄 三郎',
            'municipality': '那覇市',
            'assemblyLabel': '市議会',
            'electionCountLabel': '1期',
          },
        ],
      });

      PublicMemo memoWithV1(String date, List<String> lines) {
        return PublicMemo(
          id: int.parse(date.replaceAll('/', '')),
          noteId: 900000 + int.parse(date.replaceAll('/', '')),
          userId: 'user-a',
          title: '国民民主党 地方議員集計 $date',
          content: '現職地方議員名簿\n${lines.join('\n')}',
          category: LocalElectionShareService.publicCategory,
          metadata: <String, dynamic>{
            'type': LocalElectionShareService.metadataType,
            'source_key': 'local-election:900000${date.replaceAll('/', '')}',
            'snapshotDate': date,
          },
          likeCount: 0,
          viewCount: 0,
          isPublic: true,
          publishedAt: DateTime.utc(2026, 3, 28),
          createdAt: DateTime.utc(2026, 3, 28),
          updatedAt: DateTime.utc(2026, 3, 28),
        );
      }

      // Generate enough historical transitions to exceed 4,000 weighted chars
      // so X thread splitting for '過去の増減履歴 1..N' is exercised.
      final previousMemos = <PublicMemo>[];
      final currentLines = <String>[
        '- 北海道 / 札幌市 / 札幌市議会議員 / 北海道 太郎 / 1回',
        '- 東京都 / 千代田区 / 千代田区議会議員 / 東京 サンプル / 2回',
      ];
      for (var day = 1; day <= 60; day++) {
        final date =
            '2026/${day <= 30 ? '04' : '05'}/${(day <= 30 ? day : day - 30).toString().padLeft(2, '0')}';
        if (day > 1) {
          currentLines.add(
            '- 愛知県 / 名古屋市 / 名古屋市議会議員 / 増減テスト議員$day / 1回',
          );
        }
        previousMemos.add(memoWithV1(date, List<String>.from(currentLines)));
      }
      final prevLatest = memoWithV1('2026/12/02', <String>[
        '- 北海道 / 札幌市 / 札幌市議会議員 / 北海道 太郎 / 1回',
        '- 東京都 / 千代田区 / 千代田区議会議員 / 東京 サンプル / 2回',
        '- 愛知県 / 名古屋市 / 名古屋市議会議員 / 愛知 二郎 / 1回',
      ]);
      previousMemos.add(prevLatest);

      final draft = service.buildDraft(
        snapshot: snapshot,
        members: snapshot.members,
        previousMemo: prevLatest,
        previousMemos: previousMemos,
      );
      expect(draft.content, contains('最新の増加履歴（2026年12月3日）'));
      expect(draft.content, contains('過去の増減履歴（2026/04/01 2人〜・変化あり60回）'));
      expect(draft.content, contains('・2026/04/02（前回 2026/04/01）：2 → 3（+1）'));
      expect(
        draft.content.indexOf('最新の増加履歴'),
        lessThan(draft.content.indexOf('過去の増減履歴')),
      );

      final posts = service.buildTallyXThreadPosts(
        snapshot: snapshot,
        previousMemo: prevLatest,
        previousMemos: previousMemos,
      );
      final labels = posts.map((p) => p.label).toList();
      final diffIdx = labels.indexWhere((l) => l.startsWith('前回からの差分'));
      final historyIndices = <int>[
        for (var i = 0; i < labels.length; i++)
          if (labels[i].startsWith('過去の増減履歴')) i,
      ];
      final breakdownIdx = labels.indexWhere((l) => l.startsWith('県連別地方議員数'));
      expect(historyIndices.length, greaterThanOrEqualTo(2));
      expect(labels[historyIndices.first], '過去の増減履歴 1');
      expect(labels[historyIndices.last], '過去の増減履歴 ${historyIndices.length}');
      expect(historyIndices.first, greaterThan(diffIdx));
      expect(historyIndices.last, lessThan(breakdownIdx));
      for (final idx in historyIndices) {
        expect(
          LocalElectionShareService.xWeightedLength(posts[idx].text),
          lessThanOrEqualTo(4000),
        );
      }
    },
  );

  testWidgets(
    'loadPublishedSnapshot warms history cache and ElectionXPostComposerDialog shows 過去の増減履歴 post & guide',
    (WidgetTester tester) async {
      final snapshot = LocalElectionRealitySnapshot.fromJson({
        ...buildSnapshot().toJson(),
        'fetchedAt': '2026-12-03T09:00:00.000Z',
      });
      final m1 = PublicMemo(
        id: 1,
        noteId: 90000020260328,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/28',
        content: '現職地方議員名簿\n- 北海道 / 札幌市 / 市議 / 北海道 一郎 / 1回',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260328',
          'snapshotDate': '2026/03/28',
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 28),
        createdAt: DateTime.utc(2026, 3, 28),
        updatedAt: DateTime.utc(2026, 3, 28),
      );
      final m2 = PublicMemo(
        id: 2,
        noteId: 90000020260331,
        userId: 'user-a',
        title: '国民民主党 地方議員集計 2026/03/31',
        content: '現職地方議員名簿\n'
            '- 北海道 / 札幌市 / 市議 / 北海道 一郎 / 1回\n'
            '- 東京都 / 千代田区 / 区議 / 東京サンプル / 2期',
        category: LocalElectionShareService.publicCategory,
        metadata: const <String, dynamic>{
          'type': LocalElectionShareService.metadataType,
          'source_key': 'local-election:90000020260331',
          'snapshotDate': '2026/03/31',
        },
        likeCount: 0,
        viewCount: 0,
        isPublic: true,
        publishedAt: DateTime.utc(2026, 3, 31),
        createdAt: DateTime.utc(2026, 3, 31),
        updatedAt: DateTime.utc(2026, 3, 31),
      );

      final cachedService = LocalElectionShareService(
        _FakeSupabaseClient(),
        loadPreviousMemoHistory: ({
          required String userId,
          required int currentNoteId,
          required String currentSnapshotDate,
        }) async {
          return <PublicMemo>[m1, m2];
        },
        loadMemo: ({required int noteId, required String userId}) async => null,
      );

      await cachedService.loadPublishedSnapshot(snapshot);
      expect(
        cachedService.cachedPreviousPublishedSnapshot(snapshot)?.id,
        2,
      );
      expect(
        cachedService.cachedPreviousPublishedSnapshotHistory(snapshot),
        hasLength(2),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElectionXPostComposerDialog(
              snapshot: snapshot,
              shareService: cachedService,
              isTally: true,
              previousMemo: m2,
              previousMemos: <PublicMemo>[m1, m2],
            ),
          ),
        ),
      );

      expect(
        find.text(
          '本文をXで投稿し、案内をコピーして最初の返信に貼り付けます。'
          '前回からの差分・過去の増減履歴・県連別地方議員数・名簿は案内から順番に返信でつなげます。'
          '長い投稿にはXの長文投稿が必要です。',
        ),
        findsOneWidget,
      );
      final listScrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      for (var offset = 250.0;
          find.text('過去の増減履歴').evaluate().isEmpty &&
              offset <= listScrollable.position.maxScrollExtent + 250.0;
          offset += 250.0) {
        final target =
            offset.clamp(0.0, listScrollable.position.maxScrollExtent);
        listScrollable.position.jumpTo(target);
        await tester.pumpAndSettle();
        if (target >= listScrollable.position.maxScrollExtent) {
          break;
        }
      }
      expect(find.text('過去の増減履歴'), findsOneWidget);
    },
  );
}

class _FakeUser extends Fake implements User {
  @override
  String get id => 'user-a';
}

class _FakeAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _FakeUser();
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {
  @override
  final GoTrueClient auth = _FakeAuth();
}
