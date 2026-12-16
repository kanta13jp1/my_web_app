import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/note.dart';
import 'package:my_web_app/models/note_draft.dart';
import 'package:my_web_app/services/note_repository.dart';
import 'package:my_web_app/services/note_search.dart';

/// Issue #6920: realtime sync + conflict resolution contract.
///
/// The fake below models the server semantics the Supabase implementation
/// relies on: `updated_at` is bumped by the server on every write (the
/// `notes_updated_at` trigger), `updateIfUnchanged` only applies while the
/// caller's loaded `updated_at` still matches, and every mutation is
/// broadcast to watchers. Two "devices" are just two callers sharing one
/// repository, exactly like two app instances sharing one backend.
void main() {
  group('NoteRepository sync/conflict contract (Issue #6920)', () {
    late _SyncFakeNoteRepository repository;

    setUp(() {
      repository = _SyncFakeNoteRepository();
    });

    test('simultaneous edits on two devices never corrupt data', () async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Original', content: 'v1'),
      );

      // Both devices load the same version.
      final deviceA = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      final deviceB = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      expect(deviceA!.updatedAt, deviceB!.updatedAt);

      // Device A saves first and wins.
      final savedByA = await repository.updateIfUnchanged(
        userId: 'user-a',
        noteId: created.id,
        draft: const NoteDraft(title: 'Edited on A', content: 'from A'),
        expectedUpdatedAt: deviceA.updatedAt,
      );
      expect(savedByA.title, 'Edited on A');
      expect(savedByA.updatedAt.isAfter(deviceA.updatedAt), isTrue);

      // Device B's save is rejected as a conflict, carrying A's version,
      // and the server row still holds A's content untouched.
      NoteConflictException? conflict;
      try {
        await repository.updateIfUnchanged(
          userId: 'user-a',
          noteId: created.id,
          draft: const NoteDraft(title: 'Edited on B', content: 'from B'),
          expectedUpdatedAt: deviceB.updatedAt,
        );
        fail('expected NoteConflictException');
      } on NoteConflictException catch (e) {
        conflict = e;
      }
      expect(conflict.noteId, created.id);
      expect(conflict.serverNote?.title, 'Edited on A');
      expect(conflict.serverNote?.content, 'from A');

      final serverCopy = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      expect(serverCopy?.title, 'Edited on A');
      expect(serverCopy?.content, 'from A');

      // B keeps its edit as a copy: both versions survive, nothing lost.
      final copy = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Edited on B', content: 'from B'),
      );
      expect(copy.id, isNot(created.id));
      final all = await repository.fetchByUser(userId: 'user-a');
      expect(all, hasLength(2));
      expect(
        all.map((note) => note.content),
        containsAll(<String>['from A', 'from B']),
      );
    });

    test('guarded update succeeds when the note is unchanged since load',
        () async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Before', content: 'old'),
      );

      final updated = await repository.updateIfUnchanged(
        userId: 'user-a',
        noteId: created.id,
        draft: const NoteDraft(title: 'After', content: 'new'),
        expectedUpdatedAt: created.updatedAt,
      );

      expect(updated.title, 'After');
      expect(updated.updatedAt.isAfter(created.updatedAt), isTrue);

      // A second guarded save chained on the fresh timestamp also works.
      final again = await repository.updateIfUnchanged(
        userId: 'user-a',
        noteId: created.id,
        draft: const NoteDraft(title: 'Third', content: 'newer'),
        expectedUpdatedAt: updated.updatedAt,
      );
      expect(again.title, 'Third');
    });

    test('guarded update of another user\'s note is not a conflict leak',
        () async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Private', content: 'secret'),
      );

      await expectLater(
        repository.updateIfUnchanged(
          userId: 'user-b',
          noteId: created.id,
          draft: const NoteDraft(title: 'Hijacked'),
          expectedUpdatedAt: created.updatedAt,
        ),
        throwsStateError,
      );
      final stillThere = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      expect(stillThere?.title, 'Private');
    });

    test('watchByUser emits insert, update, and delete events', () async {
      final events = <NoteRemoteChange>[];
      final subscription =
          repository.watchByUser(userId: 'user-a').listen(events.add);

      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Watched'),
      );
      await repository.update(
        userId: 'user-a',
        noteId: created.id,
        draft: const NoteDraft(title: 'Watched v2'),
      );
      await repository.delete(userId: 'user-a', noteId: created.id);
      await pumpEventQueue();

      expect(
        events.map((event) => event.type),
        [
          NoteChangeType.inserted,
          NoteChangeType.updated,
          NoteChangeType.deleted,
        ],
      );
      expect(
        events.map((event) => event.noteId),
        [created.id, created.id, created.id],
      );
      await subscription.cancel();
    });
  });
}

/// In-memory [NoteRepository] with server-like sync semantics: a logical
/// clock strictly increases `updated_at` on every write, guarded updates
/// compare the loaded timestamp, and mutations are broadcast to watchers.
class _SyncFakeNoteRepository implements NoteRepository {
  final Map<int, Note> _rows = <int, Note>{};
  final StreamController<NoteRemoteChange> _changes =
      StreamController<NoteRemoteChange>.broadcast();
  int _nextId = 1;
  int _tick = 0;

  DateTime _now() {
    _tick += 1;
    return DateTime.utc(2026, 12, 16).add(Duration(seconds: _tick));
  }

  @override
  Future<Note> create({
    required String userId,
    required NoteDraft draft,
  }) async {
    final map = draft.toInsertMap(userId: userId);
    final now = _now();
    final note = Note.fromJson(<String, dynamic>{
      'id': _nextId++,
      'user_id': map['user_id'],
      'title': map['title'],
      'content': map['content'],
      'tags': map['tags'],
      'parent_note_id': map['parent_note_id'],
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    _rows[note.id] = note;
    _changes.add(
      NoteRemoteChange(type: NoteChangeType.inserted, noteId: note.id),
    );
    return note;
  }

  @override
  Future<List<Note>> fetchByUser({required String userId}) async {
    final notes = _rows.values.where((note) => note.userId == userId).toList()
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
    final note = _rows[noteId];
    if (note == null || note.userId != userId) {
      return null;
    }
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
    final map = draft.toUpdateMap();
    final updated = Note.fromJson(<String, dynamic>{
      ...existing.toJson(),
      'title': map['title'],
      'content': map['content'],
      'tags': map['tags'],
      'parent_note_id': map['parent_note_id'],
      'updated_at': _now().toIso8601String(),
    });
    _rows[noteId] = updated;
    _changes.add(
      NoteRemoteChange(type: NoteChangeType.updated, noteId: noteId),
    );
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
      _rows.remove(noteId);
      _changes.add(
        NoteRemoteChange(type: NoteChangeType.deleted, noteId: noteId),
      );
    }
  }

  @override
  Stream<NoteRemoteChange> watchByUser({required String userId}) {
    return _changes.stream;
  }
}
