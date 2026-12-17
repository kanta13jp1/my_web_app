import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/note.dart';
import 'package:my_web_app/models/note_draft.dart';
import 'package:my_web_app/services/note_repository.dart';
import 'package:my_web_app/services/note_search.dart';

void main() {
  group('NoteDraft', () {
    test('insert map stamps the owner and carries editable fields', () {
      const draft = NoteDraft(
        title: 'Shopping',
        content: 'Milk and eggs',
        tags: ['home', ' Home ', 'errands'],
      );

      final map = draft.toInsertMap(userId: ' user-a ');

      expect(map['user_id'], 'user-a');
      expect(map['title'], 'Shopping');
      expect(map['content'], 'Milk and eggs');
      // Tags are normalized the same way Note.fromJson reads them back:
      // trimmed and de-duplicated case-insensitively.
      expect(map['tags'], ['home', 'errands']);
      expect(map['parent_note_id'], isNull);
      // Server-managed fields are never sent by the client.
      expect(map, isNot(contains('id')));
      expect(map, isNot(contains('created_at')));
      expect(map, isNot(contains('updated_at')));
    });

    test('update map never rewrites ownership or identity', () {
      const draft = NoteDraft(title: 'T', content: 'C');

      final map = draft.toUpdateMap();

      expect(map, isNot(contains('user_id')));
      expect(map, isNot(contains('id')));
    });

    test('insert map rejects an empty user id', () {
      const draft = NoteDraft(title: 'T');
      expect(() => draft.toInsertMap(userId: '  '), throwsArgumentError);
    });
  });

  group('NoteRepository contract (per-user CRUD)', () {
    late _FakeNoteRepository repository;

    setUp(() {
      repository = _FakeNoteRepository();
    });

    test('create then read returns the note for its owner', () async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(
          title: 'First note',
          content: 'Hello',
          tags: ['work'],
        ),
      );

      expect(created.userId, 'user-a');
      expect(created.title, 'First note');
      expect(created.content, 'Hello');
      expect(created.tags, ['work']);

      final fetched = await repository.fetchById(
        userId: 'user-a',
        noteId: created.id,
      );
      expect(fetched?.id, created.id);
      expect(fetched?.title, 'First note');

      final listed = await repository.fetchByUser(userId: 'user-a');
      expect(listed.map((note) => note.id), [created.id]);
    });

    test('update changes only the owner\'s note', () async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Before', content: 'old'),
      );

      final updated = await repository.update(
        userId: 'user-a',
        noteId: created.id,
        draft: const NoteDraft(title: 'After', content: 'new'),
      );

      expect(updated.title, 'After');
      expect(updated.content, 'new');
      expect(updated.userId, 'user-a');
    });

    test('delete removes the owner\'s note', () async {
      final created = await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: 'Disposable'),
      );

      await repository.delete(userId: 'user-a', noteId: created.id);

      expect(
        await repository.fetchById(userId: 'user-a', noteId: created.id),
        isNull,
      );
      expect(await repository.fetchByUser(userId: 'user-a'), isEmpty);
    });

    test(
      'one user cannot read, update, or delete another user\'s notes',
      () async {
        final created = await repository.create(
          userId: 'user-a',
          draft: const NoteDraft(title: 'Private', content: 'secret'),
        );

        // Read isolation: listing and single fetch are scoped to the caller.
        expect(await repository.fetchByUser(userId: 'user-b'), isEmpty);
        expect(
          await repository.fetchById(userId: 'user-b', noteId: created.id),
          isNull,
        );

        // Update isolation: another user's update finds no matching row.
        await expectLater(
          repository.update(
            userId: 'user-b',
            noteId: created.id,
            draft: const NoteDraft(title: 'Hijacked'),
          ),
          throwsStateError,
        );

        // Delete isolation: another user's delete leaves the row intact.
        await repository.delete(userId: 'user-b', noteId: created.id);

        final stillThere = await repository.fetchById(
          userId: 'user-a',
          noteId: created.id,
        );
        expect(stillThere?.title, 'Private');
        expect(stillThere?.content, 'secret');
      },
    );
  });
}

/// In-memory [NoteRepository] that enforces the same owner scoping the
/// Supabase implementation and the notes RLS policies enforce: every read,
/// update, and delete is filtered by both the note id and the caller's
/// user id, so rows owned by someone else behave as if they do not exist.
class _FakeNoteRepository implements NoteRepository {
  final Map<int, Note> _rows = <int, Note>{};
  int _nextId = 1;

  @override
  Future<Note> create({
    required String userId,
    required NoteDraft draft,
  }) async {
    final map = draft.toInsertMap(userId: userId);
    final now = DateTime.utc(2026, 12, 15);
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
    return note;
  }

  @override
  Future<List<Note>> fetchByUser({required String userId}) async {
    final notes = _rows.values.where((note) => note.userId == userId).toList();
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
      'updated_at': DateTime.utc(2026, 12, 16).toIso8601String(),
    });
    _rows[noteId] = updated;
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
      _rows.remove(noteId);
    }
  }
}
