import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/note.dart';
import 'package:my_web_app/models/note_draft.dart';
import 'package:my_web_app/pages/note_library_edit_page.dart';
import 'package:my_web_app/pages/note_library_page.dart';
import 'package:my_web_app/services/note_repository.dart';
import 'package:my_web_app/services/note_search.dart';

void main() {
  group('NoteLibraryPage (Issue #6919)', () {
    late _FakeNoteRepository repository;

    setUp(() {
      repository = _FakeNoteRepository();
    });

    Future<void> pumpPage(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NoteLibraryPage(repository: repository, userId: 'user-a'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists notes with content preview and tag chips', (
      tester,
    ) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(
          title: '買い物メモ',
          content: '牛乳と卵を買う',
          tags: ['home', 'errands'],
        ),
      );
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '仕事メモ', content: '会議の準備'),
      );

      await pumpPage(tester);

      expect(find.text('買い物メモ'), findsOneWidget);
      expect(find.text('牛乳と卵を買う'), findsOneWidget);
      expect(find.text('仕事メモ'), findsOneWidget);
      // Tag appears both as a filter chip and on the note card.
      expect(find.text('home'), findsWidgets);
      expect(find.text('errands'), findsWidgets);
    });

    testWidgets('shows an empty state when the user has no notes', (
      tester,
    ) async {
      await pumpPage(tester);

      expect(find.text('ノートがありません。「新規ノート」から作成できます。'), findsOneWidget);
    });

    testWidgets('filtering by a tag chip narrows the list', (tester) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '家のノート', tags: ['home']),
      );
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '仕事のノート', tags: ['work']),
      );

      await pumpPage(tester);
      expect(find.text('家のノート'), findsOneWidget);
      expect(find.text('仕事のノート'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, 'work'));
      await tester.pumpAndSettle();

      expect(find.text('家のノート'), findsNothing);
      expect(find.text('仕事のノート'), findsOneWidget);
    });

    testWidgets('search box finds a note by a body keyword (Issue #6921)', (
      tester,
    ) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '買い物メモ', content: '牛乳と卵を買う'),
      );
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '仕事メモ', content: '会議の準備'),
      );

      await pumpPage(tester);
      expect(find.text('買い物メモ'), findsOneWidget);
      expect(find.text('仕事メモ'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('note-search-field')),
        '牛乳と卵',
      );
      // The search is debounced (250ms) before it hits the repository.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('買い物メモ'), findsOneWidget);
      expect(find.text('仕事メモ'), findsNothing);
    });

    testWidgets('search composes with the tag filter', (tester) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '家の買い物', content: '牛乳', tags: ['home']),
      );
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '仕事の買い物', content: '牛乳', tags: ['work']),
      );

      await pumpPage(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('note-search-field')),
        '牛乳',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('家の買い物'), findsOneWidget);
      expect(find.text('仕事の買い物'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, 'work'));
      await tester.pumpAndSettle();

      expect(find.text('家の買い物'), findsNothing);
      expect(find.text('仕事の買い物'), findsOneWidget);
    });

    testWidgets('search with no hits shows a search empty state', (
      tester,
    ) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '買い物メモ', content: '牛乳'),
      );

      await pumpPage(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('note-search-field')),
        '存在しない',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('「存在しない」に一致するノートはありません'), findsOneWidget);
      expect(find.text('買い物メモ'), findsNothing);
    });

    testWidgets('creates a note with tags from the editor', (tester) async {
      await pumpPage(tester);

      await tester.tap(find.text('新規ノート'));
      await tester.pumpAndSettle();
      expect(find.byType(NoteLibraryEditPage), findsOneWidget);

      final editor = find.byType(NoteLibraryEditPage);
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(0)),
        '新しいノート',
      );
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(1)),
        '本文です',
      );
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(2)),
        'idea',
      );
      await tester.tap(
        find.descendant(of: editor, matching: find.text('タグを追加')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: editor, matching: find.text('idea')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: editor,
          matching: find.widgetWithText(FilledButton, '保存'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NoteLibraryEditPage), findsNothing);
      expect(find.text('新しいノート'), findsOneWidget);

      final stored = await repository.fetchByUser(userId: 'user-a');
      expect(stored, hasLength(1));
      expect(stored.single.title, '新しいノート');
      expect(stored.single.content, '本文です');
      expect(stored.single.tags, ['idea']);
    });

    testWidgets('edits an existing note and adds a tag', (tester) async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '編集前', content: 'old', tags: ['a']),
      );

      await pumpPage(tester);
      await tester.tap(find.text('編集前'));
      await tester.pumpAndSettle();
      expect(find.byType(NoteLibraryEditPage), findsOneWidget);

      final editor = find.byType(NoteLibraryEditPage);
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(0)),
        '編集後',
      );
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(2)),
        'b',
      );
      await tester.tap(
        find.descendant(of: editor, matching: find.text('タグを追加')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: editor,
          matching: find.widgetWithText(FilledButton, '保存'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('編集後'), findsOneWidget);
      final stored = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      expect(stored?.title, '編集後');
      expect(stored?.tags, ['a', 'b']);
    });
  });
}

/// In-memory [NoteRepository] with the same per-user scoping contract as
/// the fake used by `note_repository_test.dart`.
class _FakeNoteRepository implements NoteRepository {
  final Map<int, Note> _notes = <int, Note>{};
  int _nextId = 1;

  @override
  Future<List<Note>> fetchByUser({required String userId}) async {
    final notes = _notes.values.where((note) => note.userId == userId).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List<Note>.unmodifiable(notes);
  }

  @override
  Future<List<Note>> search({
    required String userId,
    required String query,
  }) async {
    final notes = await fetchByUser(userId: userId);
    return List<Note>.unmodifiable(NoteSearch.filter(notes, query));
  }

  @override
  Future<Note?> fetchById({required String userId, required int noteId}) async {
    final note = _notes[noteId];
    if (note == null || note.userId != userId) return null;
    return note;
  }

  @override
  Future<Note> create({
    required String userId,
    required NoteDraft draft,
  }) async {
    final now = DateTime.now();
    final note = Note(
      id: _nextId++,
      userId: userId,
      title: draft.title,
      content: draft.content,
      tags: draft.normalizedTags,
      parentNoteId: draft.parentNoteId,
      createdAt: now,
      updatedAt: now,
    );
    _notes[note.id] = note;
    return note;
  }

  @override
  Future<Note> update({
    required String userId,
    required int noteId,
    required NoteDraft draft,
  }) async {
    final existing = await fetchById(userId: userId, noteId: noteId);
    if (existing == null) {
      throw StateError('Note not found');
    }
    final updated = Note(
      id: existing.id,
      userId: existing.userId,
      title: draft.title,
      content: draft.content,
      tags: draft.normalizedTags,
      parentNoteId: draft.parentNoteId,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
    );
    _notes[noteId] = updated;
    return updated;
  }

  @override
  Future<Note> updateIfUnchanged({
    required String userId,
    required int noteId,
    required NoteDraft draft,
    required DateTime expectedUpdatedAt,
  }) async {
    final existing = await fetchById(userId: userId, noteId: noteId);
    if (existing == null) {
      throw StateError('Note not found');
    }
    if (existing.updatedAt != expectedUpdatedAt) {
      throw NoteConflictException(noteId: noteId, serverNote: existing);
    }
    return update(userId: userId, noteId: noteId, draft: draft);
  }

  @override
  Stream<NoteRemoteChange> watchByUser({required String userId}) {
    return const Stream<NoteRemoteChange>.empty();
  }

  @override
  Future<void> delete({required String userId, required int noteId}) async {
    final existing = await fetchById(userId: userId, noteId: noteId);
    if (existing != null) {
      _notes.remove(noteId);
    }
  }
}
