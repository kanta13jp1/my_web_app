import 'package:flutter/material.dart';

/// ノート統合ハブに並べる 1 件分の遷移先。
class NoteHubDestination {
  const NoteHubDestination({
    required this.title,
    required this.subtitle,
    required this.route,
    required this.icon,
    required this.group,
  });

  final String title;
  final String subtitle;
  final String route;
  final IconData icon;
  final String group;
}

/// ノート統合ハブのグループ表示順。
const List<String> noteHubGroups = <String>[
  '書く・見る',
  '探す',
  '整理する',
  '共有・反応',
  '用途別',
];

/// ノート・メモ関連機能の遷移先一覧。
/// ルートはすべて main.dart の onGenerateRoute に既存の case があるもの。
const List<NoteHubDestination> noteHubDestinations = <NoteHubDestination>[
  // 書く・見る
  NoteHubDestination(
    title: 'メモ一覧',
    subtitle: '保存したメモを一覧で確認する',
    route: '/note-list',
    icon: Icons.list_alt,
    group: '書く・見る',
  ),
  NoteHubDestination(
    title: 'ノート編集・新規作成',
    subtitle: 'ノートを新しく書く・編集する',
    route: '/note-editor',
    icon: Icons.edit_note,
    group: '書く・見る',
  ),
  NoteHubDestination(
    title: 'ノートライブラリ',
    subtitle: 'タグ付きでノートを管理する',
    route: '/notes-library',
    icon: Icons.menu_book,
    group: '書く・見る',
  ),
  NoteHubDestination(
    title: '現実直視ノート',
    subtitle: '現実を書き出して向き合う',
    route: '/reality-check',
    icon: Icons.psychology_alt,
    group: '書く・見る',
  ),
  NoteHubDestination(
    title: '音声メモ・文字起こし',
    subtitle: '声で記録してテキストにする',
    route: '/voice-memo',
    icon: Icons.mic,
    group: '書く・見る',
  ),
  // 探す
  NoteHubDestination(
    title: 'AIノート検索',
    subtitle: 'AIでノートを検索する',
    route: '/ai-search',
    icon: Icons.manage_search,
    group: '探す',
  ),
  NoteHubDestination(
    title: 'セマンティック検索',
    subtitle: '意味の近さでノートを探す',
    route: '/semantic-search',
    icon: Icons.travel_explore,
    group: '探す',
  ),
  NoteHubDestination(
    title: '記憶検索',
    subtitle: '記録した記憶を横断して探す',
    route: '/memory-search',
    icon: Icons.memory,
    group: '探す',
  ),
  // 整理する
  NoteHubDestination(
    title: 'コレクション',
    subtitle: 'ノートをコレクションにまとめる',
    route: '/note-collections',
    icon: Icons.collections_bookmark,
    group: '整理する',
  ),
  NoteHubDestination(
    title: 'タグ',
    subtitle: 'タグでノートを分類する',
    route: '/note-tags',
    icon: Icons.sell,
    group: '整理する',
  ),
  NoteHubDestination(
    title: 'ノートタスク',
    subtitle: 'ノート内のタスクを確認する',
    route: '/note-tasks',
    icon: Icons.checklist,
    group: '整理する',
  ),
  NoteHubDestination(
    title: 'ナビゲーション・保存検索',
    subtitle: 'よく使う検索や移動先を保存する',
    route: '/note-navigation',
    icon: Icons.bookmarks,
    group: '整理する',
  ),
  NoteHubDestination(
    title: 'カテゴリ管理',
    subtitle: 'カテゴリを追加・編集する',
    route: '/categories',
    icon: Icons.category,
    group: '整理する',
  ),
  // 共有・反応
  NoteHubDestination(
    title: '公開メモ一覧',
    subtitle: '公開されたメモを見る',
    route: '/public-memos',
    icon: Icons.public,
    group: '共有・反応',
  ),
  NoteHubDestination(
    title: 'ノートコメント',
    subtitle: 'ノートへのコメントを確認する',
    route: '/note-comments',
    icon: Icons.comment,
    group: '共有・反応',
  ),
  NoteHubDestination(
    title: 'メモリアクション',
    subtitle: 'メモへのリアクションを確認する',
    route: '/memo-reactions',
    icon: Icons.add_reaction,
    group: '共有・反応',
  ),
  // 用途別
  NoteHubDestination(
    title: '医療メモ',
    subtitle: '通院・服薬などの医療記録を残す',
    route: '/medical-notes',
    icon: Icons.medical_information,
    group: '用途別',
  ),
];

/// 散らばったノート・メモ関連機能の入口を 1 ページに集約するハブ。
class NoteHubPage extends StatelessWidget {
  const NoteHubPage({super.key});

  static const String routeName = '/note-hub';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          'ノート・メモ関連機能の入口をここに集約しました。'
          '書く・探す・整理する・共有するなど、目的に合わせて選んでください。',
          style: theme.textTheme.bodyMedium,
        ),
      ),
    ];

    for (final group in noteHubGroups) {
      final items = noteHubDestinations
          .where((destination) => destination.group == group)
          .toList();
      if (items.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Semantics(
            header: true,
            child: Text(group, style: theme.textTheme.titleMedium),
          ),
        ),
      );
      for (final destination in items) {
        children.add(_NoteHubTile(destination: destination));
      }
    }
    children.add(const SizedBox(height: 24));

    return Scaffold(
      appBar: AppBar(title: const Text('ノート統合')),
      body: SafeArea(
        child: ListView(children: children),
      ),
    );
  }
}

class _NoteHubTile extends StatelessWidget {
  const _NoteHubTile({required this.destination});

  final NoteHubDestination destination;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Semantics(
        button: true,
        label: '${destination.title}を開く',
        hint: destination.subtitle,
        excludeSemantics: true,
        child: Tooltip(
          message: '${destination.title}を開く',
          child: ListTile(
            leading: Icon(destination.icon),
            title: Text(destination.title),
            subtitle: Text(destination.subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).pushNamed(destination.route),
          ),
        ),
      ),
    );
  }
}
