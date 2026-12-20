import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/meal_record.dart';
import '../services/meal_records_service.dart';

/// 食事の写真記録タブ (`/meal-log` の「写真記録」)。
///
/// 食べたものを写真付きで記録する。1件 = 日時 / 区分 (朝食・昼食・
/// 夕食・間食) / タイトル / メモ / 写真1枚 (任意)。データは
/// `meal_records`、写真は Storage バケット `meal-photos` (非公開) に置き、
/// RLS で本人の分だけを読み書きする。栄養素ベースの「記録」「今日の
/// サマリ」タブ (lifestyle-hub EF) とは別系統で、そちらは変更しない。
///
/// 個人の生活データを扱うため **ログイン済みユーザー限定**。
class MealPhotoTab extends StatefulWidget {
  const MealPhotoTab({super.key, this.service});

  /// データ供給 (テスト時に差し替え可能)。
  final MealRecordsService? service;

  @override
  State<MealPhotoTab> createState() => _MealPhotoTabState();
}

class _MealPhotoTabState extends State<MealPhotoTab> {
  late final MealRecordsService _service;
  List<MealRecord> _records = const <MealRecord>[];
  bool _loading = true;
  String _error = '';

  /// 署名付き URL のキャッシュ (photo_path -> Future)。
  final Map<String, Future<String>> _urlCache = <String, Future<String>>{};

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? MealRecordsService();
    if (_service.isSignedIn) {
      _reload();
    } else {
      _loading = false;
    }
  }

  Future<void> _reload() async {
    try {
      final records = await _service.fetchRecords();
      if (!mounted) return;
      setState(() {
        _records = records;
        _loading = false;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '食事記録の読み込みに失敗しました: $e';
      });
    }
  }

  Future<String> _photoUrl(String path) {
    return _urlCache.putIfAbsent(path, () => _service.signedPhotoUrl(path));
  }

  Future<void> _openEditor({MealRecord? record}) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MealRecordEditorSheet(service: _service, record: record),
    );
    if (changed == true) {
      _urlCache.clear();
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_service.isSignedIn) return _buildSignedOut();
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error.isNotEmpty) return _buildError();
    return _buildContent();
  }

  Widget _buildSignedOut() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, color: Colors.grey, size: 40),
            SizedBox(height: 12),
            Text(
              'この機能はログインが必要です',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 8),
            Text(
              '食事の写真記録は本人の生活データのため、ログインした本人だけが'
              '見られます。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () {
                setState(() => _loading = true);
                _reload();
              },
              child: const Text('再読み込み'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    final groups = <String, List<MealRecord>>{};
    for (final record in _records) {
      groups
          .putIfAbsent(mealRecordDateKey(record.eatenAt), () => <MealRecord>[])
          .add(record);
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('写真で記録する'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange[700],
                foregroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '写真は任意です。タイトルやメモだけの記録もできます。',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 16),
          if (_records.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('まだ記録がありません')),
            ),
          for (final entry in groups.entries) ...[
            _buildDateHeader(entry.key, entry.value.first.eatenAt),
            const SizedBox(height: 8),
            for (final record in entry.value) _buildRecordCard(record),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildDateHeader(String dateKey, DateTime date) {
    const weekdays = <String>['月', '火', '水', '木', '金', '土', '日'];
    final local = date.toLocal();
    final isToday = dateKey == mealRecordDateKey(DateTime.now());
    final label =
        '${local.month}月${local.day}日 (${weekdays[local.weekday - 1]})';
    return Text(
      isToday ? '$label · 今日' : label,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
    );
  }

  Widget _buildRecordCard(MealRecord record) {
    final local = record.eatenAt.toLocal();
    final time =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final memo = record.memo;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        onTap: () => _openEditor(record: record),
        leading: _buildThumbnail(record),
        title: Text(record.displayTitle),
        subtitle: Text(
          <String>[
            record.mealType.label,
            time,
            if (memo != null && memo.isNotEmpty && memo != record.displayTitle)
              memo,
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      ),
    );
  }

  Widget _buildThumbnail(MealRecord record) {
    final path = record.photoPath;
    if (path == null || path.isEmpty) {
      return Icon(Icons.restaurant, color: Colors.orange[700], size: 32);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 56,
        height: 56,
        child: FutureBuilder<String>(
          future: _photoUrl(path),
          builder: (context, snapshot) {
            final url = snapshot.data;
            if (url == null) {
              return Container(
                color: Colors.orange[50],
                child: Icon(Icons.image_outlined, color: Colors.orange[700]),
              );
            }
            return Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: Colors.orange[50],
                child: Icon(
                  Icons.broken_image_outlined,
                  color: Colors.orange[700],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 記録の追加・編集シート。
class _MealRecordEditorSheet extends StatefulWidget {
  const _MealRecordEditorSheet({required this.service, this.record});

  final MealRecordsService service;

  /// 編集対象。新規作成は `null`。
  final MealRecord? record;

  @override
  State<_MealRecordEditorSheet> createState() => _MealRecordEditorSheetState();
}

class _MealRecordEditorSheetState extends State<_MealRecordEditorSheet> {
  late MealType _mealType;
  late DateTime _eatenAt;
  late final TextEditingController _titleController;
  late final TextEditingController _memoController;

  Uint8List? _newPhotoBytes;
  String? _newPhotoName;
  bool _removePhoto = false;
  bool _saving = false;

  bool get _isEditing => widget.record != null;

  bool get _hasCurrentPhoto =>
      widget.record?.hasPhoto == true &&
      !_removePhoto &&
      _newPhotoBytes == null;

  @override
  void initState() {
    super.initState();
    final record = widget.record;
    _mealType = record?.mealType ?? MealType.breakfast;
    _eatenAt = record?.eatenAt.toLocal() ?? DateTime.now();
    _titleController = TextEditingController(text: record?.title ?? '');
    _memoController = TextEditingController(text: record?.memo ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > MealRecordsService.maxPhotoBytes) {
        _showError('写真は5MB以下にしてください');
        return;
      }
      if (!mounted) return;
      setState(() {
        _newPhotoBytes = bytes;
        _newPhotoName = picked.name;
        _removePhoto = false;
      });
    } catch (e) {
      _showError('写真の選択に失敗しました: $e');
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _eatenAt,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      _eatenAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _eatenAt.hour,
        _eatenAt.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_eatenAt),
    );
    if (picked == null) return;
    setState(() {
      _eatenAt = DateTime(
        _eatenAt.year,
        _eatenAt.month,
        _eatenAt.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final title = _titleController.text.trim();
      final memoText = _memoController.text.trim();
      final memo = memoText.isEmpty ? null : memoText;
      final record = widget.record;
      if (record == null) {
        await widget.service.createRecord(
          eatenAt: _eatenAt,
          mealType: _mealType,
          title: title,
          memo: memo,
          photoBytes: _newPhotoBytes,
          photoFileName: _newPhotoName,
        );
      } else {
        await widget.service.updateRecord(
          record: record,
          eatenAt: _eatenAt,
          mealType: _mealType,
          title: title,
          memo: memo,
          newPhotoBytes: _newPhotoBytes,
          newPhotoFileName: _newPhotoName,
          removePhoto: _removePhoto,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      _showError('保存に失敗しました: $e');
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final record = widget.record;
    if (record == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('この記録を削除しますか'),
          content: Text(record.displayTitle),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    setState(() => _saving = true);
    try {
      await widget.service.deleteRecord(record);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      _showError('削除に失敗しました: $e');
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isEditing ? '記録を編集' : '食事を記録',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final type in MealType.values)
                    ChoiceChip(
                      label: Text(type.label),
                      selected: _mealType == type,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _mealType = type),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 16),
                      label: Text(
                        '${_eatenAt.year}/${_eatenAt.month}/${_eatenAt.day}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : _pickTime,
                      icon: const Icon(Icons.schedule, size: 16),
                      label: Text(
                        '${_eatenAt.hour.toString().padLeft(2, '0')}:${_eatenAt.minute.toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'タイトル (例: トースト)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _memoController,
                decoration: const InputDecoration(
                  labelText: 'メモ (任意)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              _buildPhotoSection(),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save),
                  label: Text(_saving ? '保存中...' : '保存する'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange[700],
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _saving ? null : _delete,
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    label: const Text(
                      'この記録を削除',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoSection() {
    final newBytes = _newPhotoBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '写真 (任意・1枚)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 8),
        if (newBytes != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(newBytes, height: 160, fit: BoxFit.cover),
          ),
          const SizedBox(height: 8),
        ] else if (_hasCurrentPhoto) ...[
          FutureBuilder<String>(
            future: widget.service.signedPhotoUrl(widget.record!.photoPath!),
            builder: (context, snapshot) {
              final url = snapshot.data;
              if (url == null) return const SizedBox(height: 40);
              return ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(url, height: 160, fit: BoxFit.cover),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickPhoto,
              icon: const Icon(Icons.photo_library_outlined, size: 16),
              label: Text(
                newBytes != null || _hasCurrentPhoto ? '写真を変更' : '写真を選ぶ',
              ),
            ),
            if (newBytes != null || _hasCurrentPhoto) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _newPhotoBytes = null;
                          _newPhotoName = null;
                          _removePhoto = widget.record?.hasPhoto == true;
                        }),
                child: const Text('写真を外す'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
