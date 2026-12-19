import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_web_app/models/note.dart';
import 'package:my_web_app/models/note_draft.dart';
import 'package:my_web_app/pages/note_library_edit_page.dart';
import 'package:my_web_app/pages/note_library_page.dart';
import 'package:my_web_app/services/note_repository.dart';
import 'package:my_web_app/services/note_search.dart';

/// Minimal black-box E2E for the notes list/editor UI (Issue #6919).
///
/// Drives the real [NoteLibraryPage] and [NoteLibraryEditPage] widgets
/// through user-visible actions only (taps and text entry) against an
/// in-memory [NoteRepository], covering the acceptance criteria of
/// #6919: create, edit, and tag notes from the UI.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('notes library flow', () {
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

    testWidgets('empty state, then a note created with a tag is listed',
        (tester) async {
      await pumpPage(tester);
      expect(
        find.text('ノートがありません。「新規ノート」から作成できます。'),
        findsOneWidget,
      );

      await tester.tap(find.text('新規ノート'));
      await tester.pumpAndSettle();
      expect(find.byType(NoteLibraryEditPage), findsOneWidget);

      final editor = find.byType(NoteLibraryEditPage);
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(0)),
        '買い物メモ',
      );
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(1)),
        '牛乳と卵を買う',
      );
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(2)),
        'home',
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

      expect(find.byType(NoteLibraryEditPage), findsNothing);
      expect(find.text('買い物メモ'), findsOneWidget);
      expect(find.text('home'), findsWidgets);

      final stored = await repository.fetchByUser(userId: 'user-a');
      expect(stored.single.tags, ['home']);
    });

    testWidgets('editing a note updates its title and tags', (tester) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '編集前', content: 'old', tags: ['a']),
      );

      await pumpPage(tester);
      await tester.tap(find.text('編集前'));
      await tester.pumpAndSettle();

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
      final stored = await repository.fetchByUser(userId: 'user-a');
      expect(stored.single.title, '編集後');
      expect(stored.single.tags, ['a', 'b']);
    });

    testWidgets('tag filter narrows the list', (tester) async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '家のノート', tags: ['home']),
      );
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '仕事のノート', tags: ['work']),
      );

      await pumpPage(tester);
      await tester.tap(find.widgetWithText(FilterChip, 'work'));
      await tester.pumpAndSettle();

      expect(find.text('家のノート'), findsNothing);
      expect(find.text('仕事のノート'), findsOneWidget);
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
  Future<Note?> fetchById({
    required String userId,
    required int noteId,
  }) async {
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
