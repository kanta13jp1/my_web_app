import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:my_web_app/pages/legal_document_page.dart';
import 'package:my_web_app/pages/privacy_policy_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const JibunMobileApp());
}

class JibunMobileApp extends StatelessWidget {
  const JibunMobileApp({super.key});

  @override
  Widget build(final BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '自分株式会社',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3157D5),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      routes: {
        '/privacy': (final _) => const PrivacyPolicyPage(),
        '/tokusho': (final _) => const LegalDocumentPage(
              assetPath: 'assets/legal/tokushoho.md',
              appBarTitle: '特定商取引法に基づく表記',
              heading: 'Commercial Transaction Act',
            ),
        '/terms': (final _) => const LegalDocumentPage(
              assetPath: 'assets/legal/terms.md',
              appBarTitle: '利用規約',
              heading: 'Terms of Service',
            ),
      },
      home: const MobileReleaseShell(),
    );
  }
}

class _MobileTaskItem {
  const _MobileTaskItem({
    required this.id,
    required this.title,
    required this.done,
  });

  final String id;
  final String title;
  final bool done;

  _MobileTaskItem copyWith({final bool? done}) {
    return _MobileTaskItem(
      id: id,
      title: title,
      done: done ?? this.done,
    );
  }

  Map<String, Object> toJson() {
    return <String, Object>{
      'id': id,
      'title': title,
      'done': done,
    };
  }

  static _MobileTaskItem? fromMap(final Map<Object?, Object?> map) {
    final Object? id = map['id'];
    final Object? title = map['title'];
    final Object? done = map['done'];
    if (id is! String || title is! String || done is! bool) {
      return null;
    }
    return _MobileTaskItem(id: id, title: title, done: done);
  }
}

class _MobileHabitItem {
  const _MobileHabitItem({
    required this.id,
    required this.title,
    required this.done,
  });

  final String id;
  final String title;
  final bool done;

  _MobileHabitItem copyWith({final bool? done}) {
    return _MobileHabitItem(
      id: id,
      title: title,
      done: done ?? this.done,
    );
  }

  Map<String, Object> toJson() {
    return <String, Object>{
      'id': id,
      'title': title,
      'done': done,
    };
  }

  static _MobileHabitItem? fromMap(final Map<Object?, Object?> map) {
    final Object? id = map['id'];
    final Object? title = map['title'];
    final Object? done = map['done'];
    if (id is! String || title is! String || done is! bool) {
      return null;
    }
    return _MobileHabitItem(id: id, title: title, done: done);
  }
}

class _MobileLedgerItem {
  const _MobileLedgerItem({
    required this.id,
    required this.isIncome,
    required this.amountYen,
    required this.note,
  });

  final String id;
  final bool isIncome;
  final int amountYen;
  final String note;

  Map<String, Object> toJson() {
    return <String, Object>{
      'id': id,
      'isIncome': isIncome,
      'amountYen': amountYen,
      'note': note,
    };
  }

  static _MobileLedgerItem? fromMap(final Map<Object?, Object?> map) {
    final Object? id = map['id'];
    final Object? isIncome = map['isIncome'];
    final Object? amountYen = map['amountYen'];
    final Object? note = map['note'];
    if (id is! String ||
        isIncome is! bool ||
        amountYen is! int ||
        note is! String) {
      return null;
    }
    return _MobileLedgerItem(
      id: id,
      isIncome: isIncome,
      amountYen: amountYen,
      note: note,
    );
  }
}

class MobileReleaseShell extends StatefulWidget {
  const MobileReleaseShell({super.key});

  @override
  State<MobileReleaseShell> createState() => _MobileReleaseShellState();
}

class _MobileReleaseShellState extends State<MobileReleaseShell> {
  static const String _tasksPrefKey = 'jibun_mobile_tasks_v1';
  static const String _habitsPrefKey = 'jibun_mobile_habits_v1';
  static const String _ledgerPrefKey = 'jibun_mobile_ledger_v1';

  static const List<_MobileHabitItem> _defaultHabits = <_MobileHabitItem>[
    _MobileHabitItem(
      id: 'meal_set',
      title: '食事・洗い物・歯磨きセット',
      done: false,
    ),
    _MobileHabitItem(
      id: 'top_task',
      title: '今日の最優先1件に着手',
      done: false,
    ),
    _MobileHabitItem(
      id: 'health_check',
      title: '睡眠・体調チェックを記録',
      done: false,
    ),
    _MobileHabitItem(
      id: 'finance_check',
      title: '収支メモを1分で確認',
      done: false,
    ),
  ];

  final TextEditingController _taskController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  int _selectedIndex = 0;
  int _nextIdSeq = 1;
  bool _loading = true;
  bool _isIncome = false;
  String? _taskError;
  String? _ledgerError;

  List<_MobileTaskItem> _tasks = <_MobileTaskItem>[];
  List<_MobileHabitItem> _habits = List<_MobileHabitItem>.from(_defaultHabits);
  List<_MobileLedgerItem> _ledger = <_MobileLedgerItem>[];

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  @override
  void dispose() {
    _taskController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Object? _decodeStoredJson(final String raw) {
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  int _idSeqValue(final String id) {
    final Match? match = RegExp(r'(\d+)$').firstMatch(id);
    if (match == null) {
      return 0;
    }
    return int.tryParse(match.group(1)!) ?? 0;
  }

  int _restoredNextIdSeq(
    final List<_MobileTaskItem> tasks,
    final List<_MobileLedgerItem> ledger,
  ) {
    int maxSeq = 0;
    for (final _MobileTaskItem item in tasks) {
      final int seq = _idSeqValue(item.id);
      if (seq > maxSeq) {
        maxSeq = seq;
      }
    }
    for (final _MobileLedgerItem item in ledger) {
      final int seq = _idSeqValue(item.id);
      if (seq > maxSeq) {
        maxSeq = seq;
      }
    }
    return maxSeq + 1;
  }

  Future<void> _loadState() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<_MobileTaskItem> loadedTasks = <_MobileTaskItem>[];
    final String? tasksRaw = prefs.getString(_tasksPrefKey);
    if (tasksRaw != null && tasksRaw.isNotEmpty) {
      final Object? decoded = _decodeStoredJson(tasksRaw);
      if (decoded is List<Object?>) {
        for (final Object? entry in decoded) {
          if (entry is Map<Object?, Object?>) {
            final _MobileTaskItem? parsed = _MobileTaskItem.fromMap(entry);
            if (parsed != null) {
              loadedTasks.add(parsed);
            }
          }
        }
      }
    }

    final List<_MobileHabitItem> loadedHabits = <_MobileHabitItem>[];
    final String? habitsRaw = prefs.getString(_habitsPrefKey);
    if (habitsRaw != null && habitsRaw.isNotEmpty) {
      final Object? decoded = _decodeStoredJson(habitsRaw);
      if (decoded is List<Object?>) {
        for (final Object? entry in decoded) {
          if (entry is Map<Object?, Object?>) {
            final _MobileHabitItem? parsed = _MobileHabitItem.fromMap(entry);
            if (parsed != null) {
              loadedHabits.add(parsed);
            }
          }
        }
      }
    }

    final List<_MobileLedgerItem> loadedLedger = <_MobileLedgerItem>[];
    final String? ledgerRaw = prefs.getString(_ledgerPrefKey);
    if (ledgerRaw != null && ledgerRaw.isNotEmpty) {
      final Object? decoded = _decodeStoredJson(ledgerRaw);
      if (decoded is List<Object?>) {
        for (final Object? entry in decoded) {
          if (entry is Map<Object?, Object?>) {
            final _MobileLedgerItem? parsed = _MobileLedgerItem.fromMap(entry);
            if (parsed != null) {
              loadedLedger.add(parsed);
            }
          }
        }
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _tasks = loadedTasks;
      _habits = loadedHabits.isNotEmpty
          ? loadedHabits
          : List<_MobileHabitItem>.from(_defaultHabits);
      _ledger = loadedLedger;
      _nextIdSeq = _restoredNextIdSeq(loadedTasks, loadedLedger);
      _loading = false;
    });
  }

  Future<void> _saveTasks() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<Map<String, Object>> encoded =
        _tasks.map((final item) => item.toJson()).toList();
    await prefs.setString(_tasksPrefKey, jsonEncode(encoded));
  }

  Future<void> _saveHabits() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<Map<String, Object>> encoded =
        _habits.map((final item) => item.toJson()).toList();
    await prefs.setString(_habitsPrefKey, jsonEncode(encoded));
  }

  Future<void> _saveLedger() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<Map<String, Object>> encoded =
        _ledger.map((final item) => item.toJson()).toList();
    await prefs.setString(_ledgerPrefKey, jsonEncode(encoded));
  }

  void _showMessage(final String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addTask() async {
    final String title = _taskController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _taskError = 'タスク名を入力してください';
      });
      return;
    }
    final _MobileTaskItem next = _MobileTaskItem(
      id: 't$_nextIdSeq',
      title: title,
      done: false,
    );
    setState(() {
      _nextIdSeq += 1;
      _taskError = null;
      _tasks = <_MobileTaskItem>[next, ..._tasks];
      _taskController.clear();
    });
    await _saveTasks();
  }

  Future<void> _toggleTask(final String id) async {
    setState(() {
      _tasks = _tasks
          .map(
            (final item) =>
                item.id == id ? item.copyWith(done: !item.done) : item,
          )
          .toList();
    });
    await _saveTasks();
  }

  Future<void> _deleteTask(final String id) async {
    setState(() {
      _tasks = _tasks.where((final item) => item.id != id).toList();
    });
    await _saveTasks();
  }

  Future<void> _toggleHabit(final String id) async {
    setState(() {
      _habits = _habits
          .map(
            (final item) =>
                item.id == id ? item.copyWith(done: !item.done) : item,
          )
          .toList();
    });
    await _saveHabits();
  }

  Future<void> _resetHabits() async {
    setState(() {
      _habits =
          _habits.map((final item) => item.copyWith(done: false)).toList();
    });
    await _saveHabits();
    _showMessage('本日の習慣チェックをリセットしました');
  }

  Future<void> _addLedgerEntry() async {
    final String rawAmount = _amountController.text.trim();
    final int? amount = int.tryParse(rawAmount);
    if (amount == null || amount <= 0) {
      setState(() {
        _ledgerError = '1以上の整数（円）を入力してください';
      });
      return;
    }
    final String noteText = _noteController.text.trim();
    final _MobileLedgerItem entry = _MobileLedgerItem(
      id: 'l$_nextIdSeq',
      isIncome: _isIncome,
      amountYen: amount,
      note: noteText.isEmpty ? (_isIncome ? '収入' : '支出') : noteText,
    );
    setState(() {
      _nextIdSeq += 1;
      _ledgerError = null;
      _ledger = <_MobileLedgerItem>[entry, ..._ledger];
      _amountController.clear();
      _noteController.clear();
    });
    await _saveLedger();
  }

  Future<void> _deleteLedgerEntry(final String id) async {
    setState(() {
      _ledger = _ledger.where((final item) => item.id != id).toList();
    });
    await _saveLedger();
  }

  Future<void> _confirmAndClearAllData() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (final BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('ローカルデータを削除しますか？'),
          content: const Text(
            '端末内に保存されたタスク・習慣・収支メモをすべて初期化します。この操作は取り消せません。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              key: const ValueKey<String>('confirm-clear-data-button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除する'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) {
      return;
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tasksPrefKey);
    await prefs.remove(_habitsPrefKey);
    await prefs.remove(_ledgerPrefKey);
    if (!mounted) {
      return;
    }
    setState(() {
      _tasks = <_MobileTaskItem>[];
      _habits = List<_MobileHabitItem>.from(_defaultHabits);
      _ledger = <_MobileLedgerItem>[];
      _taskError = null;
      _ledgerError = null;
    });
    _showMessage('端末内のデータを初期化しました');
  }

  @override
  Widget build(final BuildContext context) {
    final List<String> titles = <String>[
      '今日のタスク',
      '毎日の習慣',
      '収支メモ',
      '設定・規約',
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(
        title: Text(titles[_selectedIndex]),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF101828),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: IndexedStack(
                index: _selectedIndex,
                children: [
                  _buildTasksTab(context),
                  _buildHabitsTab(context),
                  _buildLedgerTab(context),
                  _buildSettingsTab(context),
                ],
              ),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (final int index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            key: ValueKey<String>('nav-tasks'),
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: '今日',
          ),
          NavigationDestination(
            key: ValueKey<String>('nav-habits'),
            icon: Icon(Icons.check_circle_outline),
            selectedIcon: Icon(Icons.check_circle),
            label: '習慣',
          ),
          NavigationDestination(
            key: ValueKey<String>('nav-ledger'),
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: '収支',
          ),
          NavigationDestination(
            key: ValueKey<String>('nav-settings'),
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '設定',
          ),
        ],
      ),
    );
  }

  Widget _buildTasksTab(final BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final int doneCount = _tasks.where((final item) => item.done).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '自分株式会社',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                '完了 $doneCount / ${_tasks.length} 件',
                key: const ValueKey<String>('task-summary-text'),
                style: TextStyle(
                  color: colorScheme.onPrimaryContainer.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey<String>('task-input'),
                controller: _taskController,
                decoration: InputDecoration(
                  hintText: '今日やる1件を入力',
                  filled: true,
                  fillColor: Colors.white,
                  border: const OutlineInputBorder(),
                  errorText: _taskError,
                ),
                onSubmitted: (final _) => _addTask(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey<String>('add-task-button'),
              onPressed: _addTask,
              child: const Text('追加'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_tasks.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('まだタスクがありません。上の入力欄から最初の1件を追加してください。'),
            ),
          )
        else
          for (final _MobileTaskItem item in _tasks)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Checkbox(
                  key: ValueKey<String>('task-toggle-${item.id}'),
                  value: item.done,
                  onChanged: (final _) => _toggleTask(item.id),
                ),
                title: Text(
                  item.title,
                  style: TextStyle(
                    decoration: item.done
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                  ),
                ),
                trailing: IconButton(
                  key: ValueKey<String>('task-delete-${item.id}'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteTask(item.id),
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildHabitsTab(final BuildContext context) {
    final int doneCount = _habits.where((final item) => item.done).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '本日の達成 $doneCount / ${_habits.length}',
                    key: const ValueKey<String>('habit-summary-text'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                OutlinedButton(
                  key: const ValueKey<String>('reset-habits-button'),
                  onPressed: _resetHabits,
                  child: const Text('リセット'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final _MobileHabitItem item in _habits)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: CheckboxListTile(
              key: ValueKey<String>('habit-toggle-${item.id}'),
              value: item.done,
              onChanged: (final _) => _toggleHabit(item.id),
              title: Text(item.title),
            ),
          ),
      ],
    );
  }

  Widget _buildLedgerTab(final BuildContext context) {
    final int incomeTotal = _ledger
        .where((final item) => item.isIncome)
        .fold<int>(0, (final int sum, final item) => sum + item.amountYen);
    final int expenseTotal = _ledger
        .where((final item) => !item.isIncome)
        .fold<int>(0, (final int sum, final item) => sum + item.amountYen);
    final int balance = incomeTotal - expenseTotal;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '収支差額: ¥$balance',
                  key: const ValueKey<String>('ledger-balance-summary'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text('収入 ¥$incomeTotal / 支出 ¥$expenseTotal'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment<bool>(
              value: false,
              label: Text('支出'),
            ),
            ButtonSegment<bool>(
              value: true,
              label: Text('収入'),
            ),
          ],
          selected: <bool>{_isIncome},
          onSelectionChanged: (final Set<bool> next) {
            setState(() {
              _isIncome = next.first;
            });
          },
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey<String>('ledger-amount-input'),
          controller: _amountController,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: '金額（円）',
            filled: true,
            fillColor: Colors.white,
            border: const OutlineInputBorder(),
            errorText: _ledgerError,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('ledger-note-input'),
          controller: _noteController,
          decoration: const InputDecoration(
            labelText: 'メモ（任意）',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey<String>('add-ledger-button'),
          onPressed: _addLedgerEntry,
          child: const Text('記録する'),
        ),
        const SizedBox(height: 16),
        if (_ledger.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('収支の記録はまだありません。'),
            ),
          )
        else
          for (final _MobileLedgerItem item in _ledger)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(item.note),
                subtitle: Text(item.isIncome ? '収入' : '支出'),
                trailing: Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${item.isIncome ? '+' : '-'}¥${item.amountYen}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    IconButton(
                      key: ValueKey<String>('ledger-delete-${item.id}'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _deleteLedgerEntry(item.id),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildSettingsTab(final BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ご利用上の注意（非医療免責事項）',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 8),
                Text(
                  '本アプリは日常の自己管理・記録補助を目的としており、医療・診療行為、診断、治療または専門的な医療助言を行うものではありません。',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                key: const ValueKey<String>('legal-privacy'),
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text('プライバシーポリシー'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).pushNamed('/privacy'),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('legal-terms'),
                leading: const Icon(Icons.description_outlined),
                title: const Text('利用規約'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).pushNamed('/terms'),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('legal-tokusho'),
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('特定商取引法に基づく表記'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).pushNamed('/tokusho'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          key: const ValueKey<String>('clear-all-data-button'),
          onPressed: _confirmAndClearAllData,
          icon: const Icon(Icons.delete_forever_outlined),
          label: const Text('端末内データをすべて削除する'),
        ),
      ],
    );
  }
}
