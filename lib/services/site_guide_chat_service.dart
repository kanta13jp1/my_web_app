import 'ai_hub_chat_service.dart';
import '../models/site_guide_catalog_item.dart';

typedef SiteGuideChatInvoker = AiHubChatInvoker;

class SiteGuideToolSuggestion {
  final String id;
  final String title;
  final String subtitle;
  final String sectionId;
  final String sectionTitle;
  final double score;

  const SiteGuideToolSuggestion({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.sectionId,
    required this.sectionTitle,
    required this.score,
  });
}

class SiteGuideChatAnswer {
  final String text;
  final String source;
  final DateTime answeredAt;
  final bool isFallback;
  final List<SiteGuideToolSuggestion> suggestions;
  final AiHubChatObservability? observability;

  const SiteGuideChatAnswer({
    required this.text,
    required this.source,
    required this.answeredAt,
    this.isFallback = false,
    this.suggestions = const <SiteGuideToolSuggestion>[],
    this.observability,
  });
}

class SiteGuideChatService {
  final AiHubChatService _chatService;
  final List<SiteGuideCatalogItem> _catalog;
  final DateTime Function() _now;

  SiteGuideChatService({
    List<SiteGuideCatalogItem> catalog = const <SiteGuideCatalogItem>[],
    AiHubChatService? chatService,
    SiteGuideChatInvoker? invoker,
    DateTime Function()? now,
  })  : _chatService = chatService ?? AiHubChatService(invoker: invoker),
        _catalog = catalog,
        _now = now ?? DateTime.now;

  Future<SiteGuideChatAnswer> answerQuestion(
    String question, {
    String? sessionId,
  }) async {
    final normalizedQuestion = question.trim();
    final suggestions = _rankSuggestions(normalizedQuestion);
    if (normalizedQuestion.isEmpty) {
      return _buildFallbackAnswer(
        question: 'まず何から使えばいい？',
        suggestions: suggestions,
        reason: '質問が空でした。',
      );
    }

    try {
      final response = await _chatService.sendAutoChat(
        message: _buildPrompt(
          question: normalizedQuestion,
          suggestions: suggestions,
        ),
        sessionId: sessionId,
      );
      return SiteGuideChatAnswer(
        text: _normalize(response.text),
        source: response.source,
        answeredAt: _now(),
        suggestions: suggestions,
        observability: response.observability,
      );
    } catch (_) {
      return _buildFallbackAnswer(
        question: normalizedQuestion,
        suggestions: suggestions,
        reason: 'AI連携に失敗しました。',
      );
    }
  }

  SiteGuideChatAnswer _buildFallbackAnswer({
    required String question,
    required List<SiteGuideToolSuggestion> suggestions,
    required String reason,
  }) {
    final top = suggestions.take(3).toList();
    final gettingStarted = _looksLikeGettingStartedQuestion(question) &&
        !(top.isNotEmpty && _hasSpecificTopic(question));

    final summary = gettingStarted
        ? '最初は Home の「今日の1件」で今日やることを1つ確認し、その次に「最近使った機能」か「基本機能」から開くのがおすすめです。'
        : top.isNotEmpty
            ? 'いちばん近い候補は「${top.first.title}」です。'
            : '近い機能をすぐ絞れなかったので、Home の「今日の1件」か「基本機能」から入るのがおすすめです。';

    final steps = top.isEmpty
        ? '機能の全体像は Home の「基本機能」、直近に開いた機能は「最近使った機能」で確認できます。'
        : top
            .map(
              (tool) =>
                  '「${tool.title}」(${tool.sectionTitle}) - ${tool.subtitle}',
            )
            .join(' / ');

    return SiteGuideChatAnswer(
      text: '$summary $steps $reason',
      source: 'local-site-guide',
      answeredAt: _now(),
      isFallback: true,
      suggestions: top,
    );
  }

  String _buildPrompt({
    required String question,
    required List<SiteGuideToolSuggestion> suggestions,
  }) {
    final suggestionLines = suggestions.isEmpty
        ? '- 近い候補を特定できませんでした。Home の全体導線から案内してください。'
        : suggestions.take(8).map((tool) {
            return '- [${tool.sectionTitle}] ${tool.title}: ${tool.subtitle} '
                '/ keywords score=${tool.score.toStringAsFixed(1)}';
          }).join('\n');

    return '''
あなたは「自分株式会社」のサイト案内AIです。
役割は、ユーザーがこのサイトの使い方、どこを開けばいいか、どの機能から始めればいいかを迷わないように導くことです。

必ず守ること:
- 日本語で答える
- 最初に「おすすめの入口」を1つ明言する
- 続けて 2〜4 手順で説明する
- 機能名やセクション名は、このサイト内の名前をそのまま使う
- 無い機能は無いと明言し、近い機能を案内する
- 不確かなことは断定しない
- 4〜6文で簡潔に答える
- 回答に出す画面名・機能名は、候補一覧のタイトルと下記の実在入口だけにする
- 候補一覧と下記の実在入口に無い画面名・セクション名・機能名を invent しない
- QUICK ACCESS, AI FEATURE STRATEGY MONITOR, OFFICE KPI SNAPSHOT という名称は現在のホーム画面に表示されていないため使わない
- Gemini大学 や ユーザーマニュアル は、候補一覧にそのタイトルが無い限り入口として案内しない
- 質問に機能名（例: AI大学）が含まれるときは、候補一覧でその名前を含むタイトルをおすすめの入口にし、候補一覧のタイトルと下記の実在入口だけで答える
- 候補一覧のタイトルが「財務・資産管理 (CFO)」のときは、ホームのチップに表示されている名前「資産・家計管理」と呼び、CFO や CHRO などの役員室・オフィスという説明は付け加えない

このサイトの主要入口（現在のホーム画面に実在するもののみ）:
- Home (経営コックピット) の「今日の1件」: 今日やることを1つ示すカード
- Home の「最近使った機能」: 直近に開いた機能へのチップ
- Home の「人気の機能」: よく使われている機能へのチップ
- Home の「基本機能」: 機能一覧
- Home の「使い方に迷ったら」にある「サイト案内AIチャット」: 迷ったときの相談入口
- 「資産・家計管理」「まいにち1本ゲーム」「ブログ」「AI大学」など候補一覧にある実在機能名

質問に近い機能候補:
$suggestionLines

質問:
$question
''';
  }

  List<SiteGuideToolSuggestion> _rankSuggestions(String question) {
    final normalizedQuestion = _normalizeForSearch(question);
    final tokens = _questionTokens(normalizedQuestion);

    // A question naming a specific catalog topic (e.g. AI大学, 資産管理,
    // 統一地方選/700, ノート) must rank that topic first, even when it also
    // contains generic wording such as 始め方.
    final hasSpecificTopic = _hasSpecificTopic(question);

    final scored = _catalog.map((entry) {
      final title = _normalizeForSearch(entry.title);
      final subtitle = _normalizeForSearch(entry.subtitle);
      final section = _normalizeForSearch(entry.sectionTitle);
      // Generic keywords (始め方, 最初, ai, ...) would otherwise pull
      // getting-started or loosely related entries above the topic the user
      // actually asked about.
      final keywords = entry.keywords
          .map(_normalizeForSearch)
          .where((keyword) =>
              keyword.isNotEmpty && (!hasSpecificTopic || _isTopicTerm(keyword)))
          .toList();

      var score = 0.0;
      if (hasSpecificTopic) {
        if (_hitsTitleTopic(entry, normalizedQuestion)) score += 20;
        if (_hitsKeywordTopic(entry, normalizedQuestion)) score += 12;
      }
      if (normalizedQuestion.isNotEmpty) {
        if (title.contains(normalizedQuestion)) score += 12;
        if (subtitle.contains(normalizedQuestion)) score += 8;
        if (section.contains(normalizedQuestion)) score += 5;
        if (keywords.any(
          (keyword) =>
              keyword.contains(normalizedQuestion) ||
              normalizedQuestion.contains(keyword),
        )) {
          score += 10;
        }
      }

      for (final token in tokens) {
        if (token.length < 2) continue;
        if (title.contains(token)) score += 6;
        if (subtitle.contains(token)) score += 4;
        if (section.contains(token)) score += 2;
        if (keywords.any(
          (keyword) => keyword.contains(token) || token.contains(keyword),
        )) {
          score += 5;
        }
      }

      if (!hasSpecificTopic && _looksLikeGettingStartedQuestion(question)) {
        if (entry.id == 'morning-briefing') score += 8;
        if (entry.id == 'personal-dashboard') score += 8;
        if (entry.id == 'site-guide-ai') score += 4;
      }

      return SiteGuideToolSuggestion(
        id: entry.id,
        title: entry.title,
        subtitle: entry.subtitle,
        sectionId: entry.sectionId,
        sectionTitle: entry.sectionTitle,
        score: score,
      );
    }).toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    final filtered = scored.where((entry) => entry.score > 0).toList();
    if (filtered.isNotEmpty) {
      return filtered.take(5).toList();
    }

    const defaultIds = <String>[
      'morning-briefing',
      'personal-dashboard',
      'asset-management',
      'site-guide-ai',
    ];
    final defaults = <SiteGuideToolSuggestion>[];
    for (final id in defaultIds) {
      final match = scored.where((entry) => entry.id == id);
      if (match.isNotEmpty) {
        defaults.add(match.first);
      }
    }
    return defaults;
  }

  Iterable<String> _questionTokens(String question) sync* {
    final rawTokens = RegExp(r'[A-Za-z0-9ぁ-んァ-ヶ一-龠々ー]{2,}')
        .allMatches(question)
        .map((match) => match.group(0)!)
        .toSet();
    const stopWords = <String>{
      'どこ',
      'です',
      'ます',
      'したい',
      'したら',
      '使い方',
      '教えて',
      'ですか',
      'について',
      'この',
      'サイト',
      '機能',
      '画面',
    };
    for (final token in rawTokens) {
      if (!stopWords.contains(token)) {
        yield token;
      }
    }
  }

  static const _genericTerms = <String>{
    'まず',
    '最初',
    '何から',
    '初心者',
    'はじめ',
    'はじめかた',
    '始め方',
    '使い方',
    '使いかた',
    '案内',
    '入口',
    '機能',
    '画面',
    'サイト',
    'おすすめ',
  };

  bool _isTopicTerm(String term) {
    if (term.length < 2 || _genericTerms.contains(term)) return false;
    // Short ASCII terms like "ai" would match nearly every AI question.
    if (RegExp(r'^[a-z0-9]+$').hasMatch(term) && term.length < 3) return false;
    return true;
  }

  bool _hasSpecificTopic(String question) {
    final normalizedQuestion = _normalizeForSearch(question);
    if (normalizedQuestion.isEmpty) return false;
    return _catalog.any(
      (entry) =>
          _hitsTitleTopic(entry, normalizedQuestion) ||
          _hitsKeywordTopic(entry, normalizedQuestion),
    );
  }

  bool _hitsTitleTopic(SiteGuideCatalogItem entry, String normalizedQuestion) {
    return _titleTopicTerms(entry.title).any(normalizedQuestion.contains);
  }

  bool _hitsKeywordTopic(
    SiteGuideCatalogItem entry,
    String normalizedQuestion,
  ) {
    return entry.keywords
        .map(_normalizeForSearch)
        .where(_isTopicTerm)
        .any(normalizedQuestion.contains);
  }

  Iterable<String> _titleTopicTerms(String title) {
    final normalized = _normalizeForSearch(title);
    final segments = title
        .toLowerCase()
        .split(RegExp(r'[\s　・/／|｜:：、,，()（）\[\]「」]+'))
        .map(_normalizeForSearch);
    return <String>{normalized, ...segments}.where(_isTopicTerm);
  }

  bool _looksLikeGettingStartedQuestion(String question) {
    final normalized = _normalizeForSearch(question);
    return normalized.contains('まず') ||
        normalized.contains('最初') ||
        normalized.contains('何から') ||
        normalized.contains('初心者') ||
        normalized.contains('はじめかた') ||
        normalized.contains('始め方');
  }

  String _normalizeForSearch(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('　', '');
  }

  String _normalize(String text) {
    final collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.length <= 360) {
      return collapsed;
    }
    return '${collapsed.substring(0, 360)}...';
  }
}
