import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/note.dart';
import 'package:my_web_app/models/note_draft.dart';
import 'package:my_web_app/pages/note_library_edit_page.dart';
import 'package:my_web_app/pages/note_library_page.dart';
import 'package:my_web_app/services/note_repository.dart';
import 'package:my_web_app/services/note_search.dart';

/// Issue #6920: realtime refresh of the library and the edit-page
/// conflict flow, driven through a fake repository whose change stream
/// the tests push manually (standing in for Supabase Realtime events
/// arriving from another device).
void main() {
  group('Note sync UI (Issue #6920)', () {
    late _SyncFakeNoteRepository repository;

    setUp(() {
      repository = _SyncFakeNoteRepository();
    });

    Future<void> pumpLibrary(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NoteLibraryPage(repository: repository, userId: 'user-a'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('library reloads when a remote change event arrives', (
      tester,
    ) async {
      await pumpLibrary(tester);
      expect(find.text('リモートで追加'), findsNothing);

      // Another device creates a note; only the realtime event follows.
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'リモートで追加', content: '別端末から'),
      );
      expect(find.text('リモートで追加'), findsNothing);

      repository.emitRemote(
        NoteRemoteChange(type: NoteChangeType.inserted, noteId: created.id),
      );
      await tester.pumpAndSettle();

      expect(find.text('リモートで追加'), findsOneWidget);
      expect(find.text('別端末から'), findsOneWidget);
    });

    testWidgets(
      'save-time conflict keeps both versions: local edit saved as copy',
      (tester) async {
        final created = await repository.create(
          userId: 'user-a',
          draft: const NoteDraft(title: '元のタイトル', content: '元の本文'),
        );

        await pumpLibrary(tester);
        await tester.tap(find.text('元のタイトル'));
        await tester.pumpAndSettle();
        expect(find.byType(NoteLibraryEditPage), findsOneWidget);

        // Another device saves first while this editor is open.
        await repository.update(
          userId: 'user-a',
          noteId: created.id,
          draft: const NoteDraft(title: 'サーバー版タイトル', content: 'サーバー版本文'),
        );

        // This device edits and tries to save.
        final editor = find.byType(NoteLibraryEditPage);
        await tester.enterText(
          find.descendant(of: editor, matching: find.byType(TextField).at(0)),
          'この端末のタイトル',
        );
        await tester.tap(
          find.descendant(
            of: editor,
            matching: find.widgetWithText(FilledButton, '保存'),
          ),
        );
        await tester.pumpAndSettle();

        // The conflict is surfaced; neither version was overwritten and the
        // local edit is still in the form.
        expect(find.byType(NoteLibraryEditPage), findsOneWidget);
        expect(find.text('このノートは他の端末で更新されました'), findsOneWidget);
        expect(find.text('サーバー版のタイトル: サーバー版タイトル'), findsOneWidget);
        expect(find.text('この端末のタイトル'), findsOneWidget);
        final serverCopy = await repository.fetchById(
          userId: 'user-a',
          noteId: created.id,
        );
        expect(serverCopy?.title, 'サーバー版タイトル');
        expect(serverCopy?.content, 'サーバー版本文');

        // Resolving as a copy preserves both versions.
        await tester.tap(find.text('自分の編集をコピーとして保存'));
        await tester.pumpAndSettle();

        expect(find.byType(NoteLibraryEditPage), findsNothing);
        final all = await repository.fetchByUser(userId: 'user-a');
        expect(all, hasLength(2));
        expect(
          all.map((note) => note.title),
          containsAll(<String>['サーバー版タイトル', 'この端末のタイトル']),
        );
      },
    );

    testWidgets(
        'realtime event while editing raises the banner; loading the '
        'server version then saves cleanly', (tester) async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '開始タイトル', content: '開始本文'),
      );

      await pumpLibrary(tester);
      await tester.tap(find.text('開始タイトル'));
      await tester.pumpAndSettle();
      final editor = find.byType(NoteLibraryEditPage);

      // Local unsaved edit, then a remote save lands via realtime.
      await tester.enterText(
        find.descendant(of: editor, matching: find.byType(TextField).at(1)),
        '未保存の本文',
      );
      await repository.update(
        userId: 'user-a',
        noteId: created.id,
        draft: const NoteDraft(title: 'サーバー版タイトル', content: 'サーバー版本文'),
      );
      repository.emitRemote(
        NoteRemoteChange(type: NoteChangeType.updated, noteId: created.id),
      );
      await tester.pumpAndSettle();

      // The banner appears and the unsaved local text is untouched.
      expect(find.text('このノートは他の端末で更新されました'), findsOneWidget);
      expect(find.text('未保存の本文'), findsOneWidget);

      // Loading the server version adopts it and clears the conflict.
      await tester.tap(find.text('サーバー版を読み込む'));
      await tester.pumpAndSettle();
      expect(find.text('このノートは他の端末で更新されました'), findsNothing);
      expect(find.text('サーバー版タイトル'), findsOneWidget);
      expect(find.text('サーバー版本文'), findsOneWidget);

      // Saving now succeeds against the fresh server timestamp.
      await tester.tap(
        find.descendant(
          of: editor,
          matching: find.widgetWithText(FilledButton, '保存'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NoteLibraryEditPage), findsNothing);
      final stored = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      expect(stored?.title, 'サーバー版タイトル');
    });
  });
}

/// In-memory [NoteRepository] with server-like sync semantics. Mutations
/// do not emit on the watch stream by themselves; tests deliver realtime
/// events explicitly with [emitRemote] to model the network boundary.
class _SyncFakeNoteRepository implements NoteRepository {
  final Map<int, Note> _notes = <int, Note>{};
  final StreamController<NoteRemoteChange> _remote =
      StreamController<NoteRemoteChange>.broadcast();
  int _nextId = 1;
  int _tick = 0;

  DateTime _now() {
    _tick += 1;
    return DateTime.utc(2026, 12, 16).add(Duration(seconds: _tick));
  }

  void emitRemote(NoteRemoteChange change) {
    _remote.add(change);
  }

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
    final now = _now();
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
      updatedAt: _now(),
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
  Future<void> delete({required String userId, required int noteId}) async {
    final existing = await fetchById(userId: userId, noteId: noteId);
    if (existing != null) {
      _notes.remove(noteId);
    }
  }

  @override
  Stream<NoteRemoteChange> watchByUser({required String userId}) {
    return _remote.stream;
  }
}
