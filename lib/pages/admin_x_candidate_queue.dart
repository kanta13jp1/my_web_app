// R26: X投稿候補キュー(トラッカー量産の HITL 承認面)の純ロジック。
//
// 背景: データレポート型の実測が 17.2K(選挙集計) vs 1.2K(要約) vs 40(製品
// 転換)と圧倒的で、量産の生成側は既に揃っている(選挙 diff 候補=日次 cron /
// 家計トラッカー=週次 / X運用実測=週次 / briefing=候補化済み)。一方で候補は
// hub_data(source=x_post_candidate)に status=pending_approval で溜まるのに、
// 承認→投稿の操作面が無く「UUID を手掘りして workflow dispatch」する運用が
// ボトルネックだった。x.candidate.approve が approval_channel="admin_ui" を
// 想定済みなのに UI が存在しない。
//
// このファイルは一覧/承認/投稿/確定の判定ロジックを依存ゼロで提供する
// (admin_dashboard_signals.dart と同じ抽出パターン = VM テスト可能)。
// 無審査の全自動投稿は行わない(Qiita アカウント停止事件の教訓 = 自動化は
// 生成と計測まで、公開の最終判断は人間)。

/// variant → 系列ラベル。系列を増やしたら docs/X_TRACKER_SERIES_PLAYBOOK.md と
/// ここへ追記する(欠けても raw variant がそのまま表示されるだけで壊れない)。
const Map<String, String> kXTrackerSeriesLabels = <String, String>{
  'local_election_tally': '選挙集計(全文)',
  'local_election_tracker': '選挙予定スレ',
  'member_delta_national_progress': '選挙: 議員数増減',
  'scheduled_candidate_delta': '選挙: 公認・候補予定',
  'local_election_schedule_delta': '選挙: 選挙予定更新',
  'weekly_data_report': 'X運用実測',
  'household_tracker': '家計トラッカー',
  'ai_tool_tracker': 'AIツール定点観測',
  'party_gap_ranking': '選挙: 両党地力差',
  'komeito_member_tracker': '選挙: 公明党 地方議員',
  'ishin_member_tracker': '選挙: 日本維新の会 地方議員',
  'reiwa_member_tracker': '選挙: れいわ新選組 地方議員',
  'cdp_member_tracker': '選挙: 立憲民主党 地方議員',
  'jcp_member_tracker': '選挙: 日本共産党 地方議員',
};

/// variant から系列ラベルを解決する。daily_briefing 系はバリアント名が
/// A/B サフィックスで増えるため前方一致で畳む。未知は variant をそのまま返す
/// (隠すより見せる=新系列の追い漏れに気づける)。
String xTrackerSeriesLabel(String variant) {
  final key = variant.trim();
  if (key.isEmpty) return '(variant未設定)';
  final exact = kXTrackerSeriesLabels[key];
  if (exact != null) return exact;
  if (key.startsWith('daily_briefing')) return 'デイリーブリーフィング';
  return key;
}

/// hub_data 候補行の表示用サマリ。reply_texts は件数でなく**本文ごと**保持する
/// — HITL の保証は「人間が投稿される全文を見た」ことなので、リード+全リプを
/// レビュー面に出せなければ承認 UI として成立しない(レビュー F0)。
class XPostCandidateSummary {
  final String id;
  final String status;
  final String candidateType;
  final String variant;
  final String archetype;
  final String text;
  final List<String> replyTexts;
  final DateTime? generatedAt;

  const XPostCandidateSummary({
    required this.id,
    required this.status,
    required this.candidateType,
    required this.variant,
    required this.archetype,
    required this.text,
    required this.replyTexts,
    required this.generatedAt,
  });

  int get replyCount => replyTexts.length;

  String get seriesLabel => xTrackerSeriesLabel(variant);

  bool get isPendingApproval => status == 'pending_approval';

  /// 承認→投稿を実行できる状態か。edge の approveXPostCandidateMetadata は
  /// pending_approval / approved / publish_failed の3状態から承認可能
  /// (approved=投稿が途中で落ちた回、publish_failed=投稿失敗回の再試行)。
  /// pending のみ表示だと「approve 成功→x.post 失敗」の候補が panel から
  /// 消えて再試行不能になるため、この3状態を actionable として扱う。
  bool get isActionable =>
      status == 'pending_approval' ||
      status == 'approved' ||
      status == 'publish_failed';

  /// 状態の運用者向け短ラベル(pending 以外=再試行系は明示)。
  String get statusLabel {
    switch (status) {
      case 'pending_approval':
        return '承認待ち';
      case 'approved':
        return '承認済み・投稿未完(再試行可)';
      case 'publish_failed':
        return '投稿失敗(再試行可)';
      case 'posted':
        return '投稿済み';
      case 'rejected_duplicate':
        return '近似重複で見送り';
      case 'rejected':
        return '却下済み';
      default:
        return status;
    }
  }
}

/// content_archetype → 鮮度ウィンドウ。ニュース系は鮮度が命なので短い。
/// ここに無い archetype は選挙系 variant の個別判定を経て既定7日に落ちる。
const Map<String, Duration> kCandidateFreshnessWindows = <String, Duration>{
  'news_briefing': Duration(hours: 24),
  'data_report': Duration(hours: 72),
  'data_report_thread': Duration(hours: 72),
};

/// 鮮度ウィンドウの既定値 (エバーグリーン寄りの系列)。
const Duration kCandidateDefaultFreshnessWindow = Duration(days: 7);

/// 候補の鮮度ウィンドウを解決する。archetype 優先、次に選挙系 variant
/// (diff/速報系のため 72h)、最後に既定7日。
Duration candidateFreshnessWindow(XPostCandidateSummary candidate) {
  final byArchetype = kCandidateFreshnessWindows[candidate.archetype.trim()];
  if (byArchetype != null) return byArchetype;
  final variant = candidate.variant.trim();
  if (variant.startsWith('local_election') ||
      variant == 'member_delta_national_progress' ||
      variant == 'scheduled_candidate_delta' ||
      variant == 'party_gap_ranking' ||
      variant == 'komeito_member_tracker' ||
      variant == 'ishin_member_tracker' ||
      variant == 'reiwa_member_tracker' ||
      variant == 'cdp_member_tracker' ||
      variant == 'jcp_member_tracker') {
    return const Duration(hours: 72);
  }
  return kCandidateDefaultFreshnessWindow;
}

/// 鮮度切れ判定。生成時刻不明の候補は判定しない (誤ブロックより見せる方を
/// 選ぶ — 未知系列の追い漏れに気づける)。鮮度切れ候補は「承認して投稿」を
/// 無効化し、誤って古いニュースを公開する事故を防ぐ (Qiita 停止事件の教訓 =
/// 公開系の安全側デフォルト)。
bool isCandidateExpired(XPostCandidateSummary candidate, DateTime now) {
  final generatedAt = candidate.generatedAt;
  if (generatedAt == null) return false;
  final age = now.difference(generatedAt);
  if (age.isNegative) return false;
  return age > candidateFreshnessWindow(candidate);
}

/// 一覧から操作対象(actionable)だけを残す。posted / rejected_duplicate は
/// キューの仕事が終わった行なので出さない。
List<XPostCandidateSummary> actionableCandidates(
  List<XPostCandidateSummary> candidates,
) {
  return candidates
      .where((candidate) => candidate.isActionable)
      .toList(growable: false);
}

/// x.candidate.list の応答行([{id, metadata, created_at}])を表示用サマリへ。
/// 壊れた行(id/text 欠落)は捨てる。新しい順に整列。
List<XPostCandidateSummary> parseXPostCandidates(dynamic rows) {
  if (rows is! List) return const [];
  final result = <XPostCandidateSummary>[];
  for (final row in rows) {
    if (row is! Map) continue;
    final id = (row['id'] ?? '').toString().trim();
    final metadata = row['metadata'];
    if (id.isEmpty || metadata is! Map) continue;
    final text = (metadata['text'] ?? '').toString();
    if (text.trim().isEmpty) continue;
    final rawReplies = metadata['reply_texts'];
    final replyTexts = rawReplies is List
        ? rawReplies
            .map((entry) => (entry ?? '').toString())
            .where((entry) => entry.trim().isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    final generatedRaw =
        (metadata['generated_at'] ?? row['created_at'] ?? '').toString();
    result.add(
      XPostCandidateSummary(
        id: id,
        status: (metadata['status'] ?? '').toString(),
        candidateType: (metadata['candidate_type'] ?? '').toString(),
        variant: (metadata['variant'] ?? '').toString(),
        archetype: (metadata['content_archetype'] ?? '').toString(),
        text: text,
        replyTexts: replyTexts,
        generatedAt: DateTime.tryParse(generatedRaw),
      ),
    );
  }
  result.sort((a, b) {
    final at = a.generatedAt?.millisecondsSinceEpoch ?? 0;
    final bt = b.generatedAt?.millisecondsSinceEpoch ?? 0;
    return bt.compareTo(at);
  });
  return result;
}

/// 承認ダイアログに出す「投稿される全文」。リードだけでなく全リプライ本文を
/// 番号付きで連結する — 承認者が見ていない文字列は 1 文字も投稿されないこと
/// が HITL の成立条件(レビュー F0: 従来はリプライが件数表示のみで未レビュー
/// のまま公開されていた)。
String candidateFullReviewText(XPostCandidateSummary candidate) {
  final buffer = StringBuffer(candidate.text.trim());
  for (var i = 0; i < candidate.replyTexts.length; i++) {
    buffer
      ..write('\n\n━━ リプライ${i + 1}/${candidate.replyTexts.length} ━━\n')
      ..write(candidate.replyTexts[i].trim());
  }
  return buffer.toString();
}

/// 複数 status クエリの結果を id で重複排除し新しい順に統合する。status 無指定
/// の単一クエリは finalized 行(posted 等)が新しい順の window を埋め、古い
/// 承認待ちを黙って押し出す(レビュー F2)ため、status 別クエリ+統合が正。
List<XPostCandidateSummary> mergeCandidateSummaries(
  List<List<XPostCandidateSummary>> lists,
) {
  final seen = <String>{};
  final merged = <XPostCandidateSummary>[];
  for (final list in lists) {
    for (final candidate in list) {
      if (seen.add(candidate.id)) merged.add(candidate);
    }
  }
  merged.sort((a, b) {
    final at = a.generatedAt?.millisecondsSinceEpoch ?? 0;
    final bt = b.generatedAt?.millisecondsSinceEpoch ?? 0;
    return bt.compareTo(at);
  });
  return merged;
}

/// R32: 候補キューは status ごとに [kXCandidateStatusFetchLimit] 件で取得する。
/// 取得件数がこの上限に達している status は「本当は上限以上あるかもしれない」ため、
/// 上限をそのまま総数として出すと backlog を過小表示する (実際 header は数日間
/// 「承認待ち 10件」= 取得上限のまま張り付いていた)。取得窓を使い切った値は下限
/// でしかないので「N件以上」と正直に出す (streakAtWindowCap と同じ規律 /
/// [[feedback_postgrest_1000row_cap_silent_truncation]] の cap=総数 誤認防止)。
const int kXCandidateStatusFetchLimit = 10;

/// panel ヘッダの内訳ラベル。「承認待ち」に再試行行を混ぜて数えない
/// (n=0 捏造を排した R17 以降のカウンタ誠実性規律 / レビュー F3)。
String candidateQueueHeaderLabel(
  List<XPostCandidateSummary> candidates, {
  int perStatusLimit = kXCandidateStatusFetchLimit,
  Map<String, int> totalsByStatus = const <String, int>{},
}) {
  final pending = candidates.where((c) => c.isPendingApproval).length;
  final retry = candidates.length - pending;
  // 再試行は approved / publish_failed の2 status を束ねた数なので、
  // どちらか一方でも取得上限に達していれば下限扱いにする。
  final retryCapped = <String>['approved', 'publish_failed'].any(
    (status) =>
        candidates.where((c) => c.status == status).length >= perStatusLimit,
  );

  // R34: edge が limit 前の総数 (total) を返すならそれを断定表示する。
  // 「10件以上」は正直だが backlog が 11 件なのか 200 件なのか分からず行動でき
  // ないため、総数が取れるときは実数を出す。取れない (旧 edge / 取得失敗) 場合は
  // 従来どおり取得上限到達で「N件以上」へ degrade する。
  final pendingTotal = totalsByStatus['pending_approval'];
  final approvedTotal = totalsByStatus['approved'];
  final failedTotal = totalsByStatus['publish_failed'];
  final retryTotal = (approvedTotal != null && failedTotal != null)
      ? approvedTotal + failedTotal
      : null;

  final pendingLabel = pendingTotal != null
      ? '承認待ち $pendingTotal件'
      : (pending >= perStatusLimit ? '承認待ち $pending件以上' : '承認待ち $pending件');

  final effectiveRetry = retryTotal ?? retry;
  if (effectiveRetry <= 0) return pendingLabel;
  final retryLabel = retryTotal != null
      ? '再試行 $retryTotal件'
      : (retryCapped ? '再試行 $retry件以上' : '再試行 $retry件');
  return '$pendingLabel・$retryLabel';
}

/// R34: 候補キューの取得結果。`totalsByStatus` は edge の `total`
/// (limit で切る前の総数) を status 別に保持する。edge が返さなかった status は
/// 欠落し、ヘッダは従来の「N件以上」表示へ degrade する。
/// #4080: x.candidate.list の statuses[] バッチ応答 1 status 分。
/// total は limit で切る前の総数 (取得できなければ null = 「N件以上」表示へ)。
class XCandidateStatusPage {
  final List<XPostCandidateSummary> candidates;
  final int? total;

  const XCandidateStatusPage({required this.candidates, this.total});
}

class XCandidateQueueSnapshot {
  final List<XPostCandidateSummary> candidates;
  final Map<String, int> totalsByStatus;

  const XCandidateQueueSnapshot({
    required this.candidates,
    required this.totalsByStatus,
  });

  static const XCandidateQueueSnapshot empty = XCandidateQueueSnapshot(
    candidates: <XPostCandidateSummary>[],
    totalsByStatus: <String, int>{},
  );
}

/// 一覧カードの本文プレビュー(1行化+切り詰め)。
String candidatePreviewText(String text, {int maxChars = 200}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxChars) return clean;
  return '${clean.substring(0, maxChars - 1)}…';
}

/// 候補の経過時間ラベル。パース不能は空文字(表示しない)。
String candidateAgeLabel(DateTime? generatedAt, DateTime now) {
  if (generatedAt == null) return '';
  final diff = now.difference(generatedAt);
  if (diff.isNegative) return '';
  if (diff.inDays >= 1) return '${diff.inDays}日前';
  if (diff.inHours >= 1) return '${diff.inHours}時間前';
  return '1時間以内';
}

/// x.post 応答から x.candidate.finalize へ渡す result payload を組む。
/// finalize 側(finalizeXPostCandidateMetadata)は posted+tweetId で posted、
/// code=duplicate_content で rejected_duplicate、それ以外を publish_failed に
/// 落とすので、その判定材料をそのまま写す。
Map<String, dynamic> buildCandidateFinalizeResult(
  Map<String, dynamic> postResponse,
) {
  final log = postResponse['log'];
  return <String, dynamic>{
    'posted': postResponse['posted'] == true,
    if (postResponse['tweetId'] != null)
      'tweetId': postResponse['tweetId'].toString(),
    if (postResponse['replyTweetId'] != null)
      'replyTweetId': postResponse['replyTweetId'].toString(),
    if (postResponse['replyTweetIds'] is List)
      'replyTweetIds': postResponse['replyTweetIds'],
    if (postResponse['code'] != null) 'code': postResponse['code'].toString(),
    if (postResponse['error'] != null)
      'error': postResponse['error'].toString(),
    if (log is Map && log['id'] != null) 'logId': log['id'].toString(),
  };
}

/// 投稿結果 → 運用者向けメッセージ。誠実性: 見送り(近似重複)と失敗を
/// 区別し、成功は計測ループへの記録まで言い切る。
String candidatePublishOutcomeMessage(Map<String, dynamic> postResponse) {
  if (postResponse['posted'] == true) {
    return '投稿しました(x_post_log に記録済み=Archetype lift 計測対象)';
  }
  if ((postResponse['code'] ?? '') == 'duplicate_content') {
    return '直近の投稿と近似重複のため見送りました(rejected_duplicate として記録)';
  }
  final error =
      (postResponse['error'] ?? postResponse['warning'] ?? '').toString();
  return error.isEmpty ? '投稿に失敗しました' : '投稿に失敗しました: $error';
}
