import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/daily_journal_streak_service.dart';
import '../widgets/daily_journal_streak_panel.dart';

class AiUniversityStreaksPage extends StatefulWidget {
  const AiUniversityStreaksPage({
    super.key,
    this.skipRemoteFetch = false,
    this.journalStreakService = const DailyJournalStreakService(),
  });

  final bool skipRemoteFetch;
  final DailyJournalStreakService journalStreakService;

  @override
  State<AiUniversityStreaksPage> createState() =>
      _AiUniversityStreaksPageState();
}

class _AiUniversityStreaksPageState extends State<AiUniversityStreaksPage> {
  bool _loading = false;
  Map<String, dynamic>? _streak;
  List<dynamic> _leaderboard = [];
  String? _error;

  bool get _isSignedOut {
    try {
      return Supabase.instance.client.auth.currentUser == null;
    } catch (_) {
      return true;
    }
  }

  Future<void> _fetch() async {
    if (widget.skipRemoteFetch) {
      return;
    }
    if (Supabase.instance.client.auth.currentUser == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Supabase.instance.client.functions.invoke(
        'ai-hub',
        body: {'action': 'university.streak'},
      );
      final data = res.data;
      if (data is Map<String, dynamic>) {
        final streak = data['streak'];
        setState(
          () => _streak = streak is Map<String, dynamic> ? streak : null,
        );
      }
      final lb = await Supabase.instance.client.functions.invoke(
        'ai-hub',
        body: {'action': 'university.leaderboard', 'limit': 10},
      );
      final lbData = lb.data;
      if (lbData is Map && lbData['leaderboard'] is List) {
        setState(() => _leaderboard = lbData['leaderboard'] as List);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI大学 学習ストリーク'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _fetch,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'エラー: $_error',
                        style: const TextStyle(
                          color: Color(0xFFE53935),
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: _fetch,
                        child: const Text('再試行'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DailyJournalStreakPanel(
                        service: widget.journalStreakService,
                      ),
                      const SizedBox(height: 16),
                      if (!widget.skipRemoteFetch && _isSignedOut) ...[
                        Container(
                          key: const Key('ai_university_streaks_guest_banner'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline, size: 18),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'AI大学の学習ストリークとランキングを確認・記録するにはログインが必要です。',
                                  style: TextStyle(fontSize: 13, height: 1.5),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(context).pushNamed('/login'),
                                child: const Text('ログイン'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (_streak != null) ...[
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _StatItem(
                                  label: '現在のストリーク',
                                  value: '${_streak!['current_streak'] ?? 0}日',
                                  icon: '🔥',
                                ),
                                _StatItem(
                                  label: '最長ストリーク',
                                  value: '${_streak!['longest_streak'] ?? 0}日',
                                  icon: '🏆',
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (_leaderboard.isNotEmpty) ...[
                        const Text(
                          'ストリークランキング',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._leaderboard.asMap().entries.map((e) {
                          final item = e.value as Map<String, dynamic>;
                          return ListTile(
                            leading: Text(
                              '${e.key + 1}位',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                height: 1.5,
                              ),
                            ),
                            title: Text(
                              item['user_id'] as String? ?? '-',
                            ),
                            trailing: Text(
                              '${item['current_streak'] ?? 0}日 🔥',
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
    );
  }
}

class _StatItem extends StatelessWidget {
  final String label;
  final String value;
  final String icon;

  const _StatItem({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          icon,
          style: const TextStyle(
            fontSize: 32,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            height: 1.5,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}
