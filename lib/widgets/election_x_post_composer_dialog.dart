// ignore_for_file: require_trailing_commas
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/local_election_plan.dart';
import '../models/local_election_reality.dart';
import '../models/public_memo.dart';
import '../services/local_election_share_service.dart';
import '../services/public_memo_service.dart';

/// Composer dialog for a local-election thread on X.
///
/// Shows weekend-specific tabs (今週末 / 2〜28週後) with election-count
/// badges. Selecting a tab regenerates the thread preview.
class ElectionXPostComposerDialog extends StatefulWidget {
  final LocalElectionRealitySnapshot snapshot;
  final LocalElectionPlanDashboard? plan;
  final PublicMemo? publishedMemo;
  final PublicMemo? previousMemo;
  final List<PublicMemo>? previousMemos;
  final LocalElectionShareService shareService;
  final bool canApiPost;
  final bool isTally;

  /// Optional window index to pre-select (0 = 今週末, 1 = 2週後 …).
  /// When null the dialog auto-selects the first window that has elections.
  final int? initialWindowIndex;

  const ElectionXPostComposerDialog({
    super.key,
    required this.snapshot,
    required this.shareService,
    this.plan,
    this.canApiPost = false,
    this.isTally = false,
    this.publishedMemo,
    this.previousMemo,
    this.previousMemos,
    this.initialWindowIndex,
  });

  static Future<void> show(
    BuildContext context, {
    required LocalElectionRealitySnapshot snapshot,
    required LocalElectionShareService shareService,
    LocalElectionPlanDashboard? plan,
    PublicMemo? publishedMemo,
    PublicMemo? previousMemo,
    List<PublicMemo>? previousMemos,
    int? initialWindowIndex,
    bool canApiPost = false,
    bool isTally = false,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => ElectionXPostComposerDialog(
        snapshot: snapshot,
        shareService: shareService,
        plan: plan,
        canApiPost: canApiPost,
        isTally: isTally,
        publishedMemo: publishedMemo,
        previousMemo: previousMemo,
        previousMemos: previousMemos,
        initialWindowIndex: initialWindowIndex,
      ),
    );
  }

  @override
  State<ElectionXPostComposerDialog> createState() =>
      _ElectionXPostComposerDialogState();
}

class _ElectionXPostComposerDialogState
    extends State<ElectionXPostComposerDialog> {
  static const int _maxTweetLen = 280;
  static const Color _xBlue = Color(0xFF1DA1F2);

  List<TextEditingController> _controllers = [];
  int _selectedIndex = 0;
  List<String> _tallyPostLabels = const [];
  final ScrollController _weekendScrollController = ScrollController();

  // Cached election counts per window
  late final List<int> _electionCounts;

  @override
  void initState() {
    super.initState();
    if (widget.isTally) {
      final posts = widget.shareService.buildTallyXThreadPosts(
        snapshot: widget.snapshot,
        plan: widget.plan,
        previousMemo: widget.previousMemo,
        previousMemos: widget.previousMemos,
      );
      _tallyPostLabels = posts.map((post) => post.label).toList();
      _controllers =
          posts.map((post) => TextEditingController(text: post.text)).toList();
      return;
    }
    final windows = LocalElectionShareService.availableWindows;
    _electionCounts = windows
        .map(
          (w) => widget.shareService
              .schedulesForWindow(snapshot: widget.snapshot, window: w)
              .length,
        )
        .toList();
    // Use caller-supplied index when provided; otherwise auto-select first
    // weekend that has elections.
    final requestedIndex = widget.initialWindowIndex;
    _selectedIndex = requestedIndex != null
        ? requestedIndex.clamp(0, windows.length - 1)
        : _electionCounts.indexWhere((c) => c > 0).clamp(0, windows.length - 1);
    _buildControllers();
  }

  @override
  void dispose() {
    _weekendScrollController.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _buildControllers() {
    for (final c in _controllers) {
      c.dispose();
    }
    final publicUrl = widget.publishedMemo == null
        ? ''
        : PublicMemoService.buildPublicMemoUrl(widget.publishedMemo!.id);
    final window = LocalElectionShareService.availableWindows[_selectedIndex];
    final saturday = widget.shareService.scheduleWindowRange(window).start;
    final tweets = widget.shareService.buildUpcomingElectionsThread(
      snapshot: widget.snapshot,
      publicUrl: publicUrl,
      weekendSaturday: saturday,
    );
    _controllers = tweets.map((t) => TextEditingController(text: t)).toList();
  }

  void _selectWindow(int index) {
    if (_selectedIndex == index) return;
    setState(() {
      _selectedIndex = index;
      _buildControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(),
            if (widget.isTally)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(_tallyGuideText()),
              )
            else
              _buildWeekendSelector(),
            Flexible(child: _buildTweetList()),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: BoxDecoration(
        color: _xBlue.withValues(alpha: 0.08),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: Row(
        children: [
          const Icon(Icons.alternate_email, color: _xBlue, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.isTally ? '地方議員集計のXスレッド' : '地方選挙 X スレッド投稿',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: _xBlue,
                height: 1.5,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekendSelector() {
    final windows = LocalElectionShareService.availableWindows;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(
                color: Theme.of(context).colorScheme.surfaceContainerHigh)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              '投開票週末を選択',
              style: TextStyle(
                fontSize: 11,
                color: Color(0xFFB0B0B0),
                height: 1.5,
              ),
            ),
          ),
          Scrollbar(
            controller: _weekendScrollController,
            thumbVisibility: true,
            interactive: true,
            child: ScrollConfiguration(
              behavior: const _ElectionDragScrollBehavior(),
              child: SingleChildScrollView(
                controller: _weekendScrollController,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: List.generate(windows.length, (i) {
                    final w = windows[i];
                    final count = _electionCounts[i];
                    final dateRange = widget.shareService
                        .buildWindowDateRangeLabel(w)
                        .replaceAll('/', '/');
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _WeekendChip(
                        label: w.label,
                        dateRange: dateRange,
                        count: count,
                        isSelected: i == _selectedIndex,
                        onTap: () => _selectWindow(i),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTweetList() {
    if (!widget.isTally &&
        (_controllers.isEmpty ||
            (_controllers.length == 1 &&
                _controllers[0].text.endsWith('ありません。')))) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(
            '選択した週末に選挙データがありません。\n別の週末を選択するか、スケジュールを最新取得してください。',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFB0B0B0),
              height: 1.5,
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      shrinkWrap: true,
      itemCount: _controllers.length,
      separatorBuilder: (_, __) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              margin: const EdgeInsets.only(left: 20),
              width: 2,
              height: 20,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
          ],
        ),
      ),
      itemBuilder: (_, i) => _buildTweetEditor(i),
    );
  }

  Widget _buildTweetEditor(int index) {
    final controller = _controllers[index];
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final len = widget.isTally
            ? LocalElectionShareService.xWeightedLength(value.text)
            : value.text.length;
        final isOver = len > _maxTweetLen;
        // 集計スレッドは集計本文も含め全ポストが長文投稿になり得る
        // （集計本文は候補者カウンタ行の追加で 280 を超える）。
        final needsLongPost = widget.isTally && isOver;
        final showWarning = isOver && !needsLongPost;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: _xBlue,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 11, height: 1.5),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _postLabel(index),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
                Text(
                  needsLongPost ? '長文投稿' : '$len / $_maxTweetLen',
                  style: TextStyle(
                    fontSize: 12,
                    color: showWarning
                        ? Colors.red
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight:
                        showWarning ? FontWeight.bold : FontWeight.normal,
                    height: 1.5,
                  ),
                ),
                const SizedBox(width: 6),
                _SmallIconButton(
                  icon: Icons.copy,
                  tooltip: 'コピー',
                  onTap: () => _copy(index),
                ),
                if (!widget.isTally)
                  _SmallIconButton(
                    icon: Icons.open_in_new,
                    tooltip: 'Xで投稿',
                    onTap: () => _openXIntent(index),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: showWarning
                      ? Colors.red
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: TextField(
                controller: controller,
                maxLines: widget.isTally ? 8 : null,
                style: const TextStyle(fontSize: 13, height: 1.5),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.all(10),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String _tallyGuideText() {
    final extras = <String>[
      if (_tallyPostLabels.any((label) => label.startsWith('前回からの差分')))
        '前回からの差分',
      if (_tallyPostLabels.any((label) => label.startsWith('過去の増減履歴')))
        '過去の増減履歴',
      if (_tallyPostLabels.any((label) => label.startsWith('県連別地方議員数')))
        '県連別地方議員数',
      if (_tallyPostLabels.any((label) => label.startsWith('名簿'))) '名簿',
    ];
    if (extras.isEmpty) {
      return '本文をXで投稿し、案内をコピーして最初の返信に貼り付けます。';
    }
    return '本文をXで投稿し、案内をコピーして最初の返信に貼り付けます。'
        '${extras.join('・')}は案内から順番に返信でつなげます。'
        '長い投稿にはXの長文投稿が必要です。';
  }

  String _postLabel(int index) {
    if (!widget.isTally) return 'ツイート ${index + 1}';
    if (index < _tallyPostLabels.length) return _tallyPostLabels[index];
    return '名簿 ${index - 1}';
  }

  bool _apiPosting = false;

  /// R24: growth-hub x.post 経由の直接投稿。手動コピー/intent と違い x_post_log に
  /// 記録され、variant=local_election_tracker / archetype=data_report として
  /// 学習ループ(variant ranking / Archetype lift)の計測対象になる。
  Future<void> _postViaApi() async {
    if (_apiPosting) return;
    if (!widget.canApiPost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('X API投稿は管理者のみ実行できます')),
      );
      return;
    }
    final tweets = _controllers
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (tweets.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('選挙集計をX APIで投稿'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${tweets.length}件のスレッドを実投稿します（取り消し不可）。'),
              const SizedBox(height: 8),
              SelectableText(
                tweets.first.length > 500
                    ? '${tweets.first.substring(0, 500)}…'
                    : tweets.first,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Xへ投稿する'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _apiPosting = true);
    try {
      final result = await widget.shareService.postThreadToXViaApi(tweets);
      if (!mounted) return;
      final posted = result['posted'] == true;
      final tweetId = result['tweetId']?.toString() ?? '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            posted
                ? '選挙集計をAPI投稿しました（投稿ログ記録済み・実測待ち）'
                    '${tweetId.isNotEmpty ? ' https://x.com/i/status/$tweetId' : ''}'
                : 'API投稿に失敗しました: ${result['error'] ?? result['code'] ?? '不明'}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('API投稿に失敗しました: $error')),
      );
    } finally {
      if (mounted) setState(() => _apiPosting = false);
    }
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Theme.of(context).colorScheme.surfaceContainerHigh)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.copy_all, size: 15),
              label: const Text('全コピー'),
              onPressed: _controllers.isNotEmpty ? _copyAll : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _xBlue),
              icon: const Icon(Icons.send, size: 15),
              label: Text(widget.isTally ? 'Xで本文を開く' : '1つ目を投稿'),
              onPressed: _controllers.isNotEmpty ? () => _openXIntent(0) : null,
            ),
          ),
          if (widget.canApiPost && !widget.isTally) ...[
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                icon: _apiPosting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.bolt, size: 15),
                label: const Text('API投稿（投稿後に実測）'),
                onPressed: _controllers.isNotEmpty && !_apiPosting
                    ? _postViaApi
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _copy(int index) async {
    await Clipboard.setData(
      ClipboardData(text: _controllers[index].text),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${_postLabel(index)}をコピーしました'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _copyAll() async {
    if (_controllers.isEmpty) return;
    final all = _controllers.map((c) => c.text).join('\n\n---\n\n');
    await Clipboard.setData(ClipboardData(text: all));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('スレッド全体をコピーしました'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openXIntent(int index) async {
    if (index >= _controllers.length) return;
    final text = _controllers[index].text;
    final uri = Uri.https('x.com', '/intent/tweet', {'text': text});
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('X投稿画面を開けなかったため、テキストをコピーしました'),
        ),
      );
    }
  }
}

// ---------------------------------------------------------------------------

class _ElectionDragScrollBehavior extends MaterialScrollBehavior {
  const _ElectionDragScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };
}

class _WeekendChip extends StatelessWidget {
  final String label;
  final String dateRange;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  const _WeekendChip({
    required this.label,
    required this.dateRange,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  static const Color _xBlue = Color(0xFF1DA1F2);

  @override
  Widget build(BuildContext context) {
    final hasElections = count > 0;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? _xBlue
              : hasElections
                  ? _xBlue.withValues(alpha: 0.07)
                  : Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? _xBlue
                : hasElections
                    ? _xBlue.withValues(alpha: 0.4)
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSelected
                    ? Colors.white
                    : Theme.of(context).colorScheme.onSurface,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              dateRange,
              style: TextStyle(
                fontSize: 9,
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.85)
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.25)
                    : hasElections
                        ? _xBlue.withValues(alpha: 0.15)
                        : Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                hasElections ? '$count件' : 'なし',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? Colors.white
                      : hasElections
                          ? _xBlue
                          : Theme.of(context).colorScheme.outlineVariant,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _SmallIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon,
              size: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
