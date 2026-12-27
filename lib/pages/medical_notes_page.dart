import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

class MedicalNotesPage extends StatefulWidget {
  const MedicalNotesPage({super.key});

  @override
  State<MedicalNotesPage> createState() => _MedicalNotesPageState();
}

class _MedicalNotesPageState extends State<MedicalNotesPage> {
  final _supabase = Supabase.instance.client;
  bool _isLoading = true;
  List<Map<String, dynamic>> _notes = [];

  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  final _searchController = TextEditingController();
  String? _filterCategory;
  String _searchQuery = '';
  String _category = '通院記録';
  DateTime _recordDate = DateTime.now();
  bool _saving = false;

  static const _categories = ['通院記録', '処方薬', '健康診断', '手術・処置', 'その他'];

  @override
  void initState() {
    super.initState();
    _fetchNotes();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchNotes() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final data = await _supabase
          .from('notes')
          .select()
          .eq('user_id', userId)
          .ilike('title', '[Medical]%')
          .order('created_at', ascending: false)
          // 50件上限だと古い記録が一覧・検索から消えて編集も削除も
          // できなくなるため、十分な件数を取得する。
          .limit(1000);

      if (mounted) {
        setState(() {
          _notes = List<Map<String, dynamic>>.from(data);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveNote() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    if (title.isEmpty && content.isEmpty) return;

    setState(() => _saving = true);
    try {
      await _supabase.from('notes').insert({
        'user_id': userId,
        'title':
            '[Medical] [$_category] ${title.isNotEmpty ? title : DateFormat('MM/dd').format(DateTime.now())}',
        'content':
            '記録日: ${DateFormat('yyyy-MM-dd').format(_recordDate)}\n$content',
        'is_archived': false,
        'is_pinned': false,
      });

      _titleController.clear();
      _contentController.clear();
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('医療メモを保存しました')));
        _fetchNotes();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存エラー: $e')));
      }
    }
  }

  Future<void> _pickRecordDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _recordDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _recordDate = picked);
  }

  void _insertPrescriptionTemplate() {
    setState(() => _category = '処方薬');
    const block =
        '薬名（規格）: \n'
        '色・形・記号: \n'
        '効能・効果: \n'
        '用法・用量: 1回 / 1日 回 / 日分\n'
        '注意事項: \n'
        '備考: ';
    const template =
        'お薬の説明書（発行日: ）\n'
        '医療機関: \n'
        '薬局: \n'
        '点数（保険調剤明細書）: 調剤技術料 点 / 薬学管理料 点 / 薬剤料 点 / 特定保険医療材料料 点 / 合計 点\n'
        '領収: 合計 円 / 保険負担 円 / 保険外 円\n'
        '$block\n'
        '---\n'
        '$block\n'
        '紙の処分: 未処分';
    final current = _contentController.text.trim();
    _contentController.text = current.isEmpty
        ? template
        : '$current\n$template';
  }

  void _appendDrugBlock() {
    const block =
        '薬名（規格）: \n'
        '色・形・記号: \n'
        '効能・効果: \n'
        '用法・用量: 1回 / 1日 回 / 日分\n'
        '注意事項: \n'
        '備考: ';
    final current = _contentController.text.trim();
    setState(() {
      _contentController.text = current.isEmpty
          ? block
          : '$current\n---\n$block';
    });
  }

  void _appendPointsBlock() {
    const block =
        '点数（保険調剤明細書）: 調剤技術料 点 / 薬学管理料 点 / 薬剤料 点 / 特定保険医療材料料 点 / 合計 点\n'
        '点数内訳: \n'
        '領収: 合計 円 / 保険負担 円 / 保険外 円';
    final current = _contentController.text.trim();
    setState(() {
      _contentController.text = current.isEmpty ? block : '$current\n$block';
    });
  }

  String? _extractRecordDate(String content) {
    final match = RegExp(r'記録日: (\d{4}-\d{2}-\d{2})').firstMatch(content);
    return match?.group(1);
  }

  void _showNoteDetail(Map<String, dynamic> note) {
    final rawTitle = note['title']?.toString() ?? '';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_extractTitle(rawTitle)),
        content: SingleChildScrollView(
          child: SelectableText(note['content']?.toString() ?? ''),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _deleteNote(note);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('削除'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _editNote(note);
            },
            child: const Text('編集'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  }

  String _stripRecordDateLine(String content) {
    return content
        .replaceFirst(RegExp(r'^記録日: \d{4}-\d{2}-\d{2}\n?'), '')
        .trim();
  }

  Future<void> _editNote(Map<String, dynamic> note) async {
    final rawTitle = note['title']?.toString() ?? '';
    var category = _extractCategory(rawTitle);
    if (!_categories.contains(category)) category = 'その他';
    final existingDate = _extractRecordDate(note['content']?.toString() ?? '');
    var recordDate = existingDate != null
        ? DateTime.tryParse(existingDate) ?? DateTime.now()
        : DateTime.now();
    final titleController = TextEditingController(
      text: _extractTitle(rawTitle),
    );
    final contentController = TextEditingController(
      text: _stripRecordDateLine(note['content']?.toString() ?? ''),
    );
    var saving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('記録を編集'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'カテゴリ',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => category = v);
                  },
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: recordDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      setDialogState(() => recordDate = picked);
                    }
                  },
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text(
                    '記録日: ${DateFormat('yyyy-MM-dd').format(recordDate)}',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'タイトル',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: contentController,
                  decoration: const InputDecoration(
                    labelText: '詳細',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 6,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final userId = _supabase.auth.currentUser?.id;
                      if (userId == null) return;
                      setDialogState(() => saving = true);
                      try {
                        final title = titleController.text.trim();
                        final content = contentController.text.trim();
                        final updated = await _supabase
                            .from('notes')
                            .update({
                              'title':
                                  '[Medical] [$category] ${title.isNotEmpty ? title : DateFormat('MM/dd').format(recordDate)}',
                              'content':
                                  '記録日: ${DateFormat('yyyy-MM-dd').format(recordDate)}\n$content',
                            })
                            .eq('id', note['id'] as Object)
                            .eq('user_id', userId)
                            .select('id');
                        if (updated.isEmpty) {
                          throw StateError('対象の記録が見つかりませんでした');
                        }
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                      } catch (e) {
                        setDialogState(() => saving = false);
                        if (dialogContext.mounted) {
                          ScaffoldMessenger.of(
                            dialogContext,
                          ).showSnackBar(SnackBar(content: Text('更新エラー: $e')));
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    contentController.dispose();
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('医療メモを更新しました')));
      _fetchNotes();
    }
  }

  Future<void> _deleteNote(Map<String, dynamic> note) async {
    final rawTitle = note['title']?.toString() ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('記録を削除しますか？'),
        content: Text('「${_extractTitle(rawTitle)}」を削除します。この操作は取り消せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final deleted = await _supabase
          .from('notes')
          .delete()
          .eq('id', note['id'] as Object)
          .eq('user_id', userId)
          .select('id');
      if (deleted.isEmpty) {
        throw StateError('対象の記録が見つかりませんでした');
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('医療メモを削除しました')));
        _fetchNotes();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('削除エラー: $e')));
      }
    }
  }

  Color _categoryColor(String cat) {
    switch (cat) {
      case '通院記録':
        return const Color(0xFF3D5AFE);
      case '処方薬':
        return const Color(0xFF4CAF50);
      case '健康診断':
        return const Color(0xFFFF6B35);
      case '手術・処置':
        return const Color(0xFFE53935);
      default:
        return const Color(0xFF9CA3AF);
    }
  }

  String _extractCategory(String title) {
    final match = RegExp(r'\[Medical\] \[(.+?)\]').firstMatch(title);
    return match?.group(1) ?? 'その他';
  }

  String _extractTitle(String title) {
    return title.replaceFirst(RegExp(r'\[Medical\] \[.+?\] ?'), '');
  }

  List<Map<String, dynamic>> get _filteredNotes {
    final q = _searchQuery.trim().toLowerCase();
    return _notes.where((note) {
      final title = note['title']?.toString() ?? '';
      if (_filterCategory != null &&
          _extractCategory(title) != _filterCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = '$title ${note['content'] ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('医療・健康ノート'),
        backgroundColor: const Color(0xFF00796B),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '新規メモを追加',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'カテゴリ',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        isDense: true,
                      ),
                      items: _categories
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _category = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickRecordDate,
                            icon: const Icon(Icons.calendar_today, size: 16),
                            label: Text(
                              '記録日: ${DateFormat('yyyy-MM-dd').format(_recordDate)}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _insertPrescriptionTemplate,
                            icon: const Icon(
                              Icons.description_outlined,
                              size: 16,
                            ),
                            label: const Text('お薬説明書テンプレート'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _titleController,
                      decoration: InputDecoration(
                        hintText: 'タイトル（任意）: 例: 内科受診 2026/03/28',
                        hintStyle: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF6B7280)
                              : const Color(0xFF9CA3AF),
                          height: 1.5,
                        ),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        isDense: true,
                      ),
                      style: const TextStyle(fontSize: 13, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _contentController,
                      decoration: InputDecoration(
                        hintText: '詳細: 症状・診断・処方薬・次回予約日など',
                        counterText: '${_contentController.text.length}文字',
                        hintStyle: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF6B7280)
                              : const Color(0xFF9CA3AF),
                          height: 1.5,
                        ),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      maxLines: 8,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13, height: 1.5),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: _appendPointsBlock,
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            size: 16,
                          ),
                          label: const Text('点数を追加'),
                        ),
                        TextButton.icon(
                          onPressed: _appendDrugBlock,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('薬を追加'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _saveNote,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF009688),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('保存'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              '記録一覧',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: '薬名・キーワードで検索',
                prefixIcon: Icon(Icons.search, size: 18),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('すべて'),
                  selected: _filterCategory == null,
                  onSelected: (_) => setState(() => _filterCategory = null),
                ),
                ..._categories.map(
                  (c) => ChoiceChip(
                    label: Text(c),
                    selected: _filterCategory == c,
                    onSelected: (_) => setState(() => _filterCategory = c),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_isLoading)
              const Center(child: CircularProgressIndicator())
            else if (_filteredNotes.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    '該当する記録はありません',
                    style: TextStyle(color: Color(0xFF9CA3AF), height: 1.5),
                  ),
                ),
              )
            else
              ...(_filteredNotes.map((note) {
                final created = DateTime.tryParse(
                  note['created_at']?.toString() ?? '',
                );
                final recordDate = _extractRecordDate(
                  note['content']?.toString() ?? '',
                );
                final dateStr =
                    recordDate ??
                    (created != null
                        ? DateFormat('MM/dd HH:mm').format(created)
                        : '');
                final rawTitle = note['title']?.toString() ?? '';
                final category = _extractCategory(rawTitle);
                final title = _extractTitle(rawTitle);
                final color = _categoryColor(category);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () => _showNoteDetail(note),
                    leading: CircleAvatar(
                      backgroundColor: color.withAlpha(30),
                      child: Icon(
                        Icons.medical_services,
                        color: color,
                        size: 20,
                      ),
                    ),
                    title: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withAlpha(20),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            category,
                            style: TextStyle(
                              fontSize: 10,
                              color: color,
                              fontWeight: FontWeight.bold,
                              height: 1.5,
                            ),
                          ),
                        ),
                        if (title.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(fontSize: 13, height: 1.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                    subtitle: note['content']?.toString().isNotEmpty == true
                        ? Text(
                            note['content']?.toString() ?? '',
                            style: const TextStyle(fontSize: 11, height: 1.5),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          dateStr,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF9CA3AF),
                            height: 1.5,
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: '編集・削除',
                          onSelected: (value) {
                            if (value == 'edit') {
                              _editNote(note);
                            } else if (value == 'delete') {
                              _deleteNote(note);
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: ListTile(
                                leading: Icon(Icons.edit_outlined),
                                title: Text('編集'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: ListTile(
                                leading: Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                ),
                                title: Text('削除'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              })),
          ],
        ),
      ),
    );
  }
}
