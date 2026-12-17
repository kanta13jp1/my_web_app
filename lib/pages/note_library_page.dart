import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/note.dart';
import '../services/note_repository.dart';
import '../services/note_tag_service.dart';
import 'note_library_edit_page.dart';

/// Note list backed by [NoteRepository] (Issue #6919).
///
/// Shows the signed-in user's notes newest-first, filters them by tag,
/// and opens [NoteLibraryEditPage] to create or edit a note (title, body,
/// and tags). All persistence goes through the repository created for
/// Issue #6918, so the per-user scoping and RLS boundary apply unchanged.
///
/// Issue #6920: the list also subscribes to realtime note changes and
/// silently reloads when another device changes a note. Realtime is
/// additive — if it is unavailable the page keeps working with the manual
/// refresh button exactly as before.
class NoteLibraryPage extends StatefulWidget {
  const NoteLibraryPage({super.key, this.repository, this.userId});

  /// Persistence layer. Defaults to [SupabaseNoteRepository].
  final NoteRepository? repository;

  /// Owner of the listed notes. Defaults to the signed-in user's id.
  final String? userId;

  @override
  State<NoteLibraryPage> createState() => _NoteLibraryPageState();
}

class _NoteLibraryPageState extends State<NoteLibraryPage> {
  late final NoteRepository _repository;
  late final String? _userId;

  List<Note> _notes = const <Note>[];
  bool _isLoading = true;
  String? _errorMessage;
  String? _selectedTag;
  StreamSubscription<NoteRemoteChange>? _syncSubscription;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<Note>? _searchResults;
  bool _isSearching = false;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SupabaseNoteRepository();
    _userId = widget.userId ?? Supabase.instance.client.auth.currentUser?.id;
    _loadNotes();
    _subscribeToRemoteChanges();
  }

  @override
  void dispose() {
    unawaited(_syncSubscription?.cancel());
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Reloads the list whenever another device changes a note. Any failure
  /// (realtime not configured, channel closed) is ignored: the manual
  /// refresh path remains the fallback.
  void _subscribeToRemoteChanges() {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    try {
      _syncSubscription = _repository.watchByUser(userId: userId).listen(
        (_) {
          if (mounted) {
            unawaited(_loadNotes(silent: true));
          }
        },
        onError: (_) {
          // Realtime is best-effort; keep the loaded list as-is.
        },
      );
    } catch (_) {
      // Realtime unavailable — manual refresh still works.
    }
  }

  Future<void> _loadNotes({bool silent = false}) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = null;
        _notes = const <Note>[];
      });
      return;
    }
    setState(() {
      _isLoading = !silent;
      _errorMessage = null;
    });
    try {
      final notes = await _repository.fetchByUser(userId: userId);
      if (!mounted) return;
      setState(() {
        _notes = notes;
        _isLoading = false;
        if (_selectedTag != null && !_allTags.contains(_selectedTag)) {
          _selectedTag = null;
        }
      });
      if (_searchQuery.isNotEmpty) {
        await _runSearch();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'ノートの読み込みに失敗しました';
      });
    }
  }

  List<String> get _allTags {
    final byFoldedName = <String, String>{};
    for (final note in _notes) {
      for (final tag in NoteTagService.normalize(note.tags)) {
        byFoldedName.putIfAbsent(tag.toLowerCase(), () => tag);
      }
    }
    final tags = byFoldedName.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return tags;
  }

  List<Note> get _visibleNotes {
    // Full-text search (Issue #6921) narrows the list first; the tag
    // filter then composes on top of the search results.
    final base = _searchResults ?? _notes;
    final tag = _selectedTag;
    if (tag == null) return base;
    return base
        .where((note) => NoteTagService.containsTag(note.tags, tag))
        .toList();
  }

  void _onSearchChanged(String value) {
    final query = value.trim();
    setState(() {
      _searchQuery = query;
      if (query.isEmpty) {
        _searchResults = null;
        _isSearching = false;
      }
    });
    _searchDebounce?.cancel();
    if (query.isEmpty) return;
    _searchDebounce = Timer(const Duration(milliseconds: 250), _runSearch);
  }

  Future<void> _runSearch() async {
    final userId = _userId;
    final query = _searchQuery;
    if (userId == null || userId.isEmpty || query.isEmpty) return;
    setState(() {
      _isSearching = true;
    });
    try {
      final results = await _repository.search(userId: userId, query: query);
      if (!mounted || _searchQuery != query) return;
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted || _searchQuery != query) return;
      // A failed search must not blank the library: fall back to the
      // already loaded notes so the user can still browse and retry.
      setState(() {
        _searchResults = null;
        _isSearching = false;
      });
    }
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _searchResults = null;
      _isSearching = false;
    });
  }

  Future<void> _openEditor({Note? note}) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: '/notes-library'),
        builder: (_) => NoteLibraryEditPage(
          repository: _repository,
          userId: userId,
          note: note,
        ),
      ),
    );
    if (changed == true) {
      await _loadNotes();
    }
  }

  Future<void> _confirmDelete(Note note) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ノートを削除しますか？'),
        content: Text('「${_displayTitle(note)}」を削除します。この操作は取り消せません。'),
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
      await _repository.delete(userId: userId, noteId: note.id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ノートを削除しました')));
      await _loadNotes();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ノートの削除に失敗しました')));
    }
  }

  String _displayTitle(Note note) {
    final title = note.title.trim();
    return title.isEmpty ? '（無題）' : title;
  }

  @override
  Widget build(BuildContext context) {
    final userId = _userId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ノート'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '再読み込み',
            onPressed: _isLoading ? null : _loadNotes,
          ),
        ],
      ),
      floatingActionButton: userId == null || userId.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('新規ノート'),
            ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final userId = _userId;
    if (userId == null || userId.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('ノートを表示するにはログインが必要です'),
        ),
      );
    }
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_errorMessage!),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadNotes, child: const Text('再試行')),
          ],
        ),
      );
    }
    if (_notes.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('ノートがありません。「新規ノート」から作成できます。'),
        ),
      );
    }

    final visible = _visibleNotes;
    final tags = _allTags;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            key: const ValueKey<String>('note-search-field'),
            controller: _searchController,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'タイトルと本文を検索',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: '検索をクリア',
                      onPressed: _clearSearch,
                    ),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        if (_isSearching)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: LinearProgressIndicator(),
          ),
        if (tags.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                for (final tag in tags)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(tag),
                      selected: _selectedTag == tag,
                      onSelected: (selected) {
                        setState(() {
                          _selectedTag = selected ? tag : null;
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    _searchQuery.isNotEmpty
                        ? '「$_searchQuery」に一致するノートはありません'
                        : 'このタグのノートはありません',
                  ),
                )
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final note = visible[index];
                    return _NoteCard(
                      note: note,
                      displayTitle: _displayTitle(note),
                      onTap: () => _openEditor(note: note),
                      onDelete: () => _confirmDelete(note),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.displayTitle,
    required this.onTap,
    required this.onDelete,
  });

  final Note note;
  final String displayTitle;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final updated = DateFormat('yyyy/MM/dd HH:mm').format(note.updatedAt);
    final preview = note.content.trim().replaceAll('\n', ' ');
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: ListTile(
        title: Text(displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (preview.isNotEmpty)
              Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text('更新: $updated', style: theme.textTheme.bodySmall),
            if (note.tags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in note.tags)
                    Chip(
                      label: Text(tag),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                ],
              ),
            ],
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline),
          tooltip: '削除',
          onPressed: onDelete,
        ),
        onTap: onTap,
      ),
    );
  }
}
