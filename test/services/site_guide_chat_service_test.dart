import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/site_guide_catalog_item.dart';
import 'package:my_web_app/services/site_guide_chat_service.dart';

void main() {
  test('answerQuestion returns AI response with ranked suggestions', () async {
    final service = SiteGuideChatService(
      catalog: const <SiteGuideCatalogItem>[
        SiteGuideCatalogItem(
          id: 'asset-management',
          sectionId: 'office',
          sectionTitle: 'Office',
          title: '資産管理',
          subtitle: 'お金の入口',
          keywords: <String>['資産管理', 'お金', '家計'],
        ),
      ],
      invoker: (body) async {
        expect(body['action'], 'provider.chat_auto');
        expect((body['message'] as String), contains('資産管理はどこですか'));
        return <String, dynamic>{
          'success': true,
          'text': '資産管理は Office セクションから開けます。',
          'observability': <String, dynamic>{
            'provider': 'deepinfra',
            'latency_ms': 280,
            'trace_id': 'trace-abcdefgh',
            'session_id': 'session-zxyw',
          },
          'provider': 'deepinfra',
        };
      },
    );

    final answer = await service.answerQuestion('資産管理はどこですか');

    expect(answer.text, '資産管理は Office セクションから開けます。');
    expect(answer.source, 'ai-hub provider.chat_auto / deepinfra');
    expect(answer.observability?.latencyMs, 280);
    expect(answer.isFallback, isFalse);
    expect(
      answer.suggestions.any((tool) => tool.id == 'asset-management'),
      isTrue,
    );
  });

  test('answerQuestion falls back locally when AI fails', () async {
    final service = SiteGuideChatService(
      catalog: const <SiteGuideCatalogItem>[
        SiteGuideCatalogItem(
          id: 'morning-briefing',
          sectionId: 'today',
          sectionTitle: 'Today',
          title: 'モーニングブリーフィング',
          subtitle: '今日の最初の一手',
          keywords: <String>['最初', '使い方', '朝'],
        ),
      ],
      invoker: (_) async => throw Exception('temporary failure'),
    );

    final answer = await service.answerQuestion('まずは何を使えばよいですか');

    expect(answer.source, 'local-site-guide');
    expect(answer.isFallback, isTrue);
    expect(answer.suggestions, isNotEmpty);
  });

  const staleHomeNames = <String>[
    'QUICK ACCESS',
    'AI FEATURE STRATEGY MONITOR',
    'OFFICE KPI SNAPSHOT',
  ];

  test('getting-started prompt only names real Home entrances', () async {
    String? sentMessage;
    final service = SiteGuideChatService(
      catalog: const <SiteGuideCatalogItem>[
        SiteGuideCatalogItem(
          id: 'asset-management',
          sectionId: 'office',
          sectionTitle: 'Office',
          title: '資産・家計管理',
          subtitle: 'お金の入口',
          keywords: <String>['資産管理', 'お金', '家計'],
        ),
      ],
      invoker: (body) async {
        sentMessage = body['message'] as String;
        return <String, dynamic>{
          'success': true,
          'text': 'まずは Home の「今日の1件」から始めましょう。',
          'observability': <String, dynamic>{
            'provider': 'deepinfra',
            'latency_ms': 120,
            'trace_id': 'trace-start001',
            'session_id': 'session-start',
          },
          'provider': 'deepinfra',
        };
      },
    );

    await service.answerQuestion('まず何から使えばいい？');

    final prompt = sentMessage!;
    expect(prompt, contains('今日の1件'));
    expect(prompt, contains('最近使った機能'));
    // The stale names may appear only inside the explicit "do not use" rule.
    final promptWithoutBanRule = prompt
        .split('\n')
        .where((line) => !line.contains('使わない'))
        .join('\n');
    for (final name in staleHomeNames) {
      expect(promptWithoutBanRule, isNot(contains(name)));
    }
  });

  test('every candidate question prompt bans stale names and maps CFO title',
      () async {
    const candidateQuestions = <String>[
      'まず何から使えばいい？',
      '資産管理はどこ？',
      '統一地方選700必達管理室の見方は？',
      'AI大学の始め方は？',
      'ノート機能はどこ？',
    ];
    final sentMessages = <String>[];
    final service = SiteGuideChatService(
      catalog: const <SiteGuideCatalogItem>[
        SiteGuideCatalogItem(
          id: 'asset-management',
          sectionId: 'office',
          sectionTitle: 'Office',
          title: '財務・資産管理 (CFO)',
          subtitle: 'お金の入口',
          keywords: <String>['資産管理', 'お金', '家計'],
        ),
        SiteGuideCatalogItem(
          id: 'election-700',
          sectionId: 'office',
          sectionTitle: 'Office',
          title: '統一地方選700必達管理室',
          subtitle: '選挙目標の進捗管理',
          keywords: <String>['統一地方選', '選挙', '700'],
        ),
        SiteGuideCatalogItem(
          id: 'ai-university',
          sectionId: 'learn',
          sectionTitle: '学ぶ',
          title: 'AI大学',
          subtitle: 'AIプロバイダーを学ぶ',
          keywords: <String>['AI大学', '学習'],
        ),
        SiteGuideCatalogItem(
          id: 'notes',
          sectionId: 'basic',
          sectionTitle: '基本機能',
          title: 'ノート',
          subtitle: 'メモを書く',
          keywords: <String>['ノート', 'メモ'],
        ),
      ],
      invoker: (body) async {
        sentMessages.add(body['message'] as String);
        return <String, dynamic>{
          'success': true,
          'text': 'Home の「基本機能」から開けます。',
          'observability': <String, dynamic>{
            'provider': 'deepinfra',
            'latency_ms': 100,
            'trace_id': 'trace-cand0001',
            'session_id': 'session-cand',
          },
          'provider': 'deepinfra',
        };
      },
    );

    for (final question in candidateQuestions) {
      sentMessages.clear();
      await service.answerQuestion(question);
      expect(sentMessages, hasLength(1), reason: question);
      final prompt = sentMessages.single;
      expect(prompt, contains(question), reason: question);

      // Stale names may appear only in the single explicit ban rule line.
      final staleLines = prompt
          .split('\n')
          .where((line) => staleHomeNames.any(line.contains))
          .toList();
      expect(staleLines, hasLength(1), reason: question);
      expect(staleLines.single, contains('使わない'), reason: question);
      for (final name in staleHomeNames) {
        expect(staleLines.single, contains(name), reason: question);
      }

      expect(
        prompt,
        contains('「財務・資産管理 (CFO)」のときは、ホームのチップに表示されている名前「資産・家計管理」と呼び'),
        reason: question,
      );
      expect(prompt, contains('候補一覧のタイトルと下記の実在入口だけ'),
          reason: question);
    }
  });

  const relevanceCatalog = <SiteGuideCatalogItem>[
    SiteGuideCatalogItem(
      id: 'morning-briefing',
      sectionId: 'today',
      sectionTitle: 'Today',
      title: 'モーニングブリーフィング',
      subtitle: '今日の最初の一手',
      keywords: <String>['最初', '始め方', '使い方', '朝'],
    ),
    SiteGuideCatalogItem(
      id: 'personal-dashboard',
      sectionId: 'today',
      sectionTitle: 'Today',
      title: 'パーソナルダッシュボード',
      subtitle: 'まず全体を見る',
      keywords: <String>['まず', '始め方', 'ダッシュボード'],
    ),
    SiteGuideCatalogItem(
      id: 'site-guide-ai',
      sectionId: 'help',
      sectionTitle: '使い方に迷ったら',
      title: 'サイト案内AI',
      subtitle: '迷ったときの相談入口',
      keywords: <String>['使い方', '案内', 'AI'],
    ),
    SiteGuideCatalogItem(
      id: 'emergency-board',
      sectionId: 'office',
      sectionTitle: 'Office',
      title: '緊急取締役会',
      subtitle: 'AIで重要な意思決定をすぐ行う',
      keywords: <String>['緊急', '取締役会', 'AI'],
    ),
    SiteGuideCatalogItem(
      id: 'ai-photo-advisor',
      sectionId: 'tools',
      sectionTitle: 'ツール',
      title: 'AI写真アドバイザー',
      subtitle: '写真をAIが講評',
      keywords: <String>['写真', 'AI'],
    ),
    SiteGuideCatalogItem(
      id: 'ai-university-toeic',
      sectionId: 'learn',
      sectionTitle: '学ぶ',
      title: 'AI大学 TOEIC対策',
      subtitle: 'AIと一緒にTOEICスコアを伸ばす',
      keywords: <String>['AI大学', 'TOEIC', '英語'],
    ),
    SiteGuideCatalogItem(
      id: 'asset-management',
      sectionId: 'office',
      sectionTitle: 'Office',
      title: '財務・資産管理 (CFO)',
      subtitle: 'お金の入口',
      keywords: <String>['資産管理', 'お金', '家計'],
    ),
    SiteGuideCatalogItem(
      id: 'notes',
      sectionId: 'basic',
      sectionTitle: '基本機能',
      title: 'ノート',
      subtitle: 'メモを書く',
      keywords: <String>['ノート', 'メモ'],
    ),
  ];

  const unrelatedIds = <String>[
    'morning-briefing',
    'personal-dashboard',
    'site-guide-ai',
    'emergency-board',
    'ai-photo-advisor',
  ];

  SiteGuideChatService relevanceService(List<String> sentMessages) {
    return SiteGuideChatService(
      catalog: relevanceCatalog,
      invoker: (body) async {
        sentMessages.add(body['message'] as String);
        return <String, dynamic>{
          'success': true,
          'text': '候補一覧から開けます。',
          'observability': <String, dynamic>{
            'provider': 'deepinfra',
            'latency_ms': 100,
            'trace_id': 'trace-relv0001',
            'session_id': 'session-relv',
          },
          'provider': 'deepinfra',
        };
      },
    );
  }

  test('specific-topic 始め方 questions rank the topic entry first', () async {
    const cases = <String, String>{
      'AI大学の始め方は？': 'ai-university-toeic',
      '資産管理の始め方は？': 'asset-management',
      'ノートの始め方は？': 'notes',
    };
    final sentMessages = <String>[];
    final service = relevanceService(sentMessages);

    for (final entry in cases.entries) {
      final answer = await service.answerQuestion(entry.key);
      expect(answer.suggestions, isNotEmpty, reason: entry.key);
      expect(answer.suggestions.first.id, entry.value, reason: entry.key);
      final top3 = answer.suggestions.take(3).map((tool) => tool.id).toList();
      for (final id in unrelatedIds) {
        expect(top3, isNot(contains(id)), reason: '${entry.key} / $id');
      }
    }
  });

  test('AI大学 prompt lists the AI大学 entry first and bans invented entrances',
      () async {
    final sentMessages = <String>[];
    await relevanceService(sentMessages).answerQuestion('AI大学の始め方は？');

    final prompt = sentMessages.single;
    final candidateLines = prompt
        .split('\n')
        .where((line) => line.startsWith('- ['))
        .toList();
    expect(candidateLines, isNotEmpty);
    expect(candidateLines.first, contains('AI大学 TOEIC対策'));
    expect(candidateLines.join('\n'), isNot(contains('緊急取締役会')));
    expect(candidateLines.join('\n'), isNot(contains('AI写真アドバイザー')));
    expect(
      prompt,
      contains('Gemini大学 や ユーザーマニュアル は、候補一覧にそのタイトルが無い限り入口として案内しない'),
    );
    expect(prompt, contains('候補一覧のタイトルと下記の実在入口だけで答える'));
  });

  test('generic getting-started question still boosts Today entries', () async {
    final sentMessages = <String>[];
    final answer =
        await relevanceService(sentMessages).answerQuestion('まず何から使えばいい？');

    final top2 = answer.suggestions.take(2).map((tool) => tool.id).toSet();
    expect(top2, <String>{'morning-briefing', 'personal-dashboard'});
  });

  test('fallback for specific-topic 始め方 question names the topic first',
      () async {
    final service = SiteGuideChatService(
      catalog: relevanceCatalog,
      invoker: (_) async => throw Exception('temporary failure'),
    );

    final answer = await service.answerQuestion('AI大学の始め方は？');

    expect(answer.isFallback, isTrue);
    expect(answer.suggestions.first.id, 'ai-university-toeic');
    expect(answer.text, startsWith('いちばん近い候補は「AI大学 TOEIC対策」です。'));
    expect(answer.text, isNot(contains('緊急取締役会')));
    expect(answer.text, isNot(contains('Gemini大学')));
    expect(answer.text, isNot(contains('ユーザーマニュアル')));
  });

  test('fallback answers do not name stale Home sections', () async {
    final withCatalog = SiteGuideChatService(
      catalog: const <SiteGuideCatalogItem>[
        SiteGuideCatalogItem(
          id: 'site-guide-ai',
          sectionId: 'help',
          sectionTitle: '使い方に迷ったら',
          title: 'サイト案内AI',
          subtitle: '迷ったときの相談入口',
          keywords: <String>['使い方', '案内'],
        ),
      ],
      invoker: (_) async => throw Exception('temporary failure'),
    );
    final emptyCatalog = SiteGuideChatService(
      invoker: (_) async => throw Exception('temporary failure'),
    );

    final answers = <SiteGuideChatAnswer>[
      await withCatalog.answerQuestion('まず何から使えばいい？'),
      await emptyCatalog.answerQuestion('まず何から使えばいい？'),
      await emptyCatalog.answerQuestion('xyz'),
      await emptyCatalog.answerQuestion(''),
    ];

    for (final answer in answers) {
      expect(answer.isFallback, isTrue);
      expect(answer.text, contains('今日の1件'));
      for (final name in staleHomeNames) {
        expect(answer.text, isNot(contains(name)));
      }
      expect(answer.text, isNot(contains('ユーザーマニュアル')));
      expect(answer.text, isNot(contains('モーニングブリーフィング')));
    }
  });
}
