import 'dart:async';

import 'package:flutter/material.dart';

import '../models/note.dart';
import '../models/note_draft.dart';
import '../services/note_repository.dart';
import '../services/note_tag_service.dart';

/// Create/edit form for a single note (Issue #6919).
///
/// Edits the title, body, and tags of a note and persists them through
/// [NoteRepository]: a new note goes to `create`, an existing note to
/// `update`. Tags are added one by one from the tag field and normalized
/// with [NoteTagService] (trimmed, de-duplicated case-insensitively),
/// matching how they are stored and read back. Pops with `true` when a
/// change was saved or the note was deleted.
///
/// Issue #6920: saving an existing note uses optimistic concurrency
/// (`updateIfUnchanged` guarded by the loaded `updated_at`). If another
/// device saved first, the local text is never overwritten and the server
/// copy is never clobbered either: a conflict banner offers to load the
/// server version or to keep the local edit as a separate copy. Realtime
/// events for this note surface the same banner as soon as a remote save
/// lands while the user is editing.
class NoteLibraryEditPage extends StatefulWidget {
  const NoteLibraryEditPage({
    super.key,
    required this.repository,
    required this.userId,
    this.note,
  });

  final NoteRepository repository;
  final String userId;

  /// The note being edited, or null when creating a new note.
  final Note? note;

  @override
  State<NoteLibraryEditPage> createState() => _NoteLibraryEditPageState();
}

class _NoteLibraryEditPageState extends State<NoteLibraryEditPage> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  final TextEditingController _tagController = TextEditingController();
  late List<String> _tags;
  bool _isSaving = false;

  /// `updated_at` of the note as loaded (or last saved) on this device.
  /// Saves are guarded by this value; see [NoteRepository.updateIfUnchanged].
  DateTime? _loadedUpdatedAt;

  /// The winning server copy when a conflict has been detected.
  Note? _conflictServerNote;
  bool _conflictServerDeleted = false;

  StreamSubscription<NoteRemoteChange>? _syncSubscription;

  bool get _isEditing => widget.note != null;

  bool get _hasConflict =>
      _conflictServerNote != null || _conflictServerDeleted;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note?.title ?? '');
    _contentController = TextEditingController(
      text: widget.note?.content ?? '',
    );
    _tags = NoteTagService.normalize(widget.note?.tags);
    _loadedUpdatedAt = widget.note?.updatedAt;
    _subscribeToRemoteChanges();
  }

  @override
  void dispose() {
    unawaited(_syncSubscription?.cancel());
    _titleController.dispose();
    _contentController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  /// Watches realtime changes for this note. A remote save while the form
  /// still matches the loaded copy is adopted silently; a remote save
  /// while the user has unsaved edits raises the conflict banner instead
  /// of touching the form. Failures are ignored — the save-time guard is
  /// the actual correctness mechanism.
  void _subscribeToRemoteChanges() {
    final note = widget.note;
    if (note == null) return;
    try {
      _syncSubscription = widget.repository
          .watchByUser(userId: widget.userId)
          .listen(
            (change) {
              if (change.noteId != null && change.noteId != note.id) return;
              unawaited(_handleRemoteChange(change));
            },
            onError: (_) {
              // Realtime is best-effort; the save-time guard still applies.
            },
          );
    } catch (_) {
      // Realtime unavailable — editing keeps working without it.
    }
  }

  Future<void> _handleRemoteChange(NoteRemoteChange change) async {
    final note = widget.note;
    if (note == null || !mounted || _isSaving || _hasConflict) return;
    if (change.type == NoteChangeType.deleted) {
      setState(() {
        _conflictServerNote = null;
        _conflictServerDeleted = true;
      });
      return;
    }
    final serverNote = await widget.repository.fetchById(
      userId: widget.userId,
      noteId: note.id,
    );
    if (!mounted || serverNote == null) return;
    if (serverNote.updatedAt == _loadedUpdatedAt) return;
    if (_isDirty()) {
      setState(() {
        _conflictServerNote = serverNote;
        _conflictServerDeleted = false;
      });
    } else {
      _adoptServerNote(serverNote);
    }
  }

  /// Whether the form still differs from the loaded note.
  bool _isDirty() {
    final note = widget.note;
    if (note == null) return false;
    if (_titleController.text.trim() != note.title) return true;
    if (_contentController.text != note.content) return true;
    final loadedTags = NoteTagService.normalize(note.tags);
    final currentTags = NoteTagService.normalize(_tags);
    if (loadedTags.length != currentTags.length) return true;
    for (var i = 0; i < loadedTags.length; i++) {
      if (loadedTags[i] != currentTags[i]) return true;
    }
    return false;
  }

  void _adoptServerNote(Note serverNote) {
    setState(() {
      _titleController.text = serverNote.title;
      _contentController.text = serverNote.content;
      _tags = NoteTagService.normalize(serverNote.tags);
      _loadedUpdatedAt = serverNote.updatedAt;
      _conflictServerNote = null;
      _conflictServerDeleted = false;
    });
  }

  /// Keeps the local edit by saving it as a new note, leaving the server
  /// copy untouched. Used from the conflict banner.
  Future<void> _saveAsCopy() async {
    final draft = _buildDraft();
    if (draft == null) return;
    setState(() {
      _isSaving = true;
    });
    try {
      await widget.repository.create(userId: widget.userId, draft: draft);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('コピーとしての保存に失敗しました')));
    }
  }

  NoteDraft? _buildDraft() {
    final title = _titleController.text.trim();
    final content = _contentController.text;
    if (title.isEmpty && content.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('タイトルまたは本文を入力してください')));
      return null;
    }
    // Flush a tag still sitting in the input field so it is not lost.
    final pendingTag = _tagController.text.trim();
    final tags = pendingTag.isEmpty
        ? _tags
        : NoteTagService.normalize(<String>[..._tags, pendingTag]);
    return NoteDraft(
      title: title,
      content: content,
      tags: tags,
      parentNoteId: widget.note?.parentNoteId,
    );
  }

  void _addTag() {
    final candidate = _tagController.text.trim();
    if (candidate.isEmpty) return;
    setState(() {
      _tags = NoteTagService.normalize(<String>[..._tags, candidate]);
      _tagController.clear();
    });
  }

  void _removeTag(String tag) {
    setState(() {
      _tags = _tags.where((t) => t != tag).toList();
    });
  }

  Future<void> _save() async {
    final draft = _buildDraft();
    if (draft == null) return;

    setState(() {
      _isSaving = true;
    });
    try {
      if (_isEditing) {
        final expected = _loadedUpdatedAt;
        if (expected == null) {
          await widget.repository.update(
            userId: widget.userId,
            noteId: widget.note!.id,
            draft: draft,
          );
        } else {
          await widget.repository.updateIfUnchanged(
            userId: widget.userId,
            noteId: widget.note!.id,
            draft: draft,
            expectedUpdatedAt: expected,
          );
        }
      } else {
        await widget.repository.create(userId: widget.userId, draft: draft);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on NoteConflictException catch (conflict) {
      if (!mounted) return;
      // Never overwrite the server copy and never drop the local edit:
      // keep editing and let the user pick a resolution in the banner.
      setState(() {
        _isSaving = false;
        _conflictServerNote = conflict.serverNote;
        _conflictServerDeleted = conflict.serverNote == null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ノートの保存に失敗しました')));
    }
  }

  Widget _buildConflictBanner() {
    final serverNote = _conflictServerNote;
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _conflictServerDeleted
                  ? 'このノートは他の端末で削除されました'
                  : 'このノートは他の端末で更新されました',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            const Text('編集中の内容はそのまま残っています。どちらを残すか選んでください。'),
            if (serverNote != null) ...[
              const SizedBox(height: 8),
              Text('サーバー版のタイトル: ${serverNote.title}'),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (serverNote != null)
                  FilledButton.tonal(
                    onPressed: _isSaving
                        ? null
                        : () => _adoptServerNote(serverNote),
                    child: const Text('サーバー版を読み込む'),
                  ),
                FilledButton.tonal(
                  onPressed: _isSaving ? null : _saveAsCopy,
                  child: const Text('自分の編集をコピーとして保存'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final note = widget.note;
    if (note == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ノートを削除しますか？'),
        content: const Text('この操作は取り消せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.delete(userId: widget.userId, noteId: note.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ノートの削除に失敗しました')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'ノートを編集' : '新規ノート'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '削除',
              onPressed: _isSaving ? null : _delete,
            ),
          TextButton(
            onPressed: _isSaving ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_hasConflict) ...[
            _buildConflictBanner(),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'タイトル',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _contentController,
            decoration: const InputDecoration(
              labelText: '本文',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
            minLines: 6,
            maxLines: null,
            keyboardType: TextInputType.multiline,
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _tagController,
                  decoration: const InputDecoration(
                    labelText: 'タグ',
                    hintText: 'タグ名を入力',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addTag(),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FilledButton.tonal(
                  onPressed: _addTag,
                  child: const Text('タグを追加'),
                ),
              ),
            ],
          ),
          if (_tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final tag in _tags)
                  Chip(label: Text(tag), onDeleted: () => _removeTag(tag)),
              ],
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _isSaving ? null : _save,
            child: Text(_isSaving ? '保存中…' : '保存'),
          ),
        ],
      ),
    );
  }
}
