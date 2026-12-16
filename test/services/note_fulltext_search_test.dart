import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/note.dart';
import 'package:my_web_app/models/note_draft.dart';
import 'package:my_web_app/services/note_repository.dart';
import 'package:my_web_app/services/note_search.dart';

const _searchMigrationPath =
    'supabase/migrations/20261216120000_add_notes_fulltext_search.sql';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Note _note({
  required int id,
  String userId = 'user-a',
  String title = '',
  String content = '',
  List<String> tags = const <String>[],
}) {
  final now = DateTime.utc(2026, 12, 16);
  return Note(
    id: id,
    userId: userId,
    title: title,
    content: content,
    tags: tags,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('NoteSearch matcher (client fallback semantics, Issue #6921)', () {
    final shopping = _note(id: 1, title: '買い物メモ', content: '牛乳と卵を買う。パンも忘れずに。');
    final meeting = _note(
      id: 2,
      title: 'Weekly Meeting',
      content: 'Prepare the release checklist',
    );

    test('hits on a title keyword', () {
      expect(NoteSearch.matches(meeting, 'meeting'), isTrue);
      expect(NoteSearch.filter([shopping, meeting], '買い物'), [shopping]);
    });

    test('hits on a body keyword', () {
      expect(NoteSearch.matches(meeting, 'checklist'), isTrue);
      expect(NoteSearch.matches(shopping, 'checklist'), isFalse);
    });

    test('misses when no term appears in title or body', () {
      expect(NoteSearch.filter([shopping, meeting], '存在しない言葉'), isEmpty);
    });

    test('matches a partial Japanese phrase inside the body', () {
      // Postgres 'simple' FTS cannot segment Japanese, so partial
      // phrases must match as substrings — the server does this with
      // pg_trgm ILIKE and the client fallback mirrors it here.
      expect(NoteSearch.matches(shopping, '牛乳と卵'), isTrue);
      expect(NoteSearch.matches(shopping, 'を買う'), isTrue);
    });

    test('is case-insensitive and requires every term (AND)', () {
      expect(NoteSearch.matches(meeting, 'WEEKLY checklist'), isTrue);
      expect(NoteSearch.matches(meeting, 'weekly missing'), isFalse);
    });

    test('an empty query matches every note', () {
      expect(NoteSearch.matches(shopping, ''), isTrue);
      expect(NoteSearch.matches(shopping, '  '), isTrue);
      expect(NoteSearch.filter([shopping, meeting], ''), [shopping, meeting]);
    });
  });

  group('NoteRepository search contract (Issue #6921)', () {
    late _FakeNoteRepository repository;

    setUp(() {
      repository = _FakeNoteRepository();
    });

    Future<void> seed() async {
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '買い物メモ', content: '牛乳と卵を買う'),
      );
      await repository.create(
        userId: 'user-a',
        draft: const NoteDraft(title: '仕事メモ', content: '会議の準備と議事録'),
      );
      await repository.create(
        userId: 'user-b',
        draft: const NoteDraft(title: '買い物メモ', content: '他人の牛乳'),
      );
    }

    test('search finds the target note by a body keyword', () async {
      await seed();

      final hits = await repository.search(userId: 'user-a', query: '議事録');

      expect(hits.map((note) => note.title), ['仕事メモ']);
    });

    test('search finds a note by a partial Japanese phrase', () async {
      await seed();

      final hits = await repository.search(userId: 'user-a', query: '牛乳と卵');

      expect(hits.map((note) => note.title), ['買い物メモ']);
    });

    test('search returns nothing for a missing keyword', () async {
      await seed();

      expect(
        await repository.search(userId: 'user-a', query: '存在しない'),
        isEmpty,
      );
    });

    test('search never returns another user\'s notes', () async {
      await seed();

      final hits = await repository.search(userId: 'user-a', query: '牛乳');

      expect(hits, hasLength(1));
      expect(hits.single.userId, 'user-a');
    });

    test('an empty search query returns all of the user\'s notes', () async {
      await seed();

      final hits = await repository.search(userId: 'user-a', query: ' ');

      expect(hits, hasLength(2));
    });
  });

  group('notes full-text search migration (Issue #6921)', () {
    late final String sql;

    setUpAll(() {
      sql = _read(_searchMigrationPath);
    });

    test('enables pg_trgm for Japanese substring search', () {
      expect(sql, contains('create extension if not exists pg_trgm;'));
    });

    test('adds a generated tsvector column over title and content', () {
      expect(sql, contains('add column if not exists search_vector tsvector'));
      expect(sql, contains('generated always as'));
      expect(sql, contains("to_tsvector('simple', coalesce(title, ''))"));
      expect(sql, contains("to_tsvector('simple', coalesce(content, ''))"));
      expect(sql, contains('stored'));
    });

    test('indexes the vector and both text columns with GIN', () {
      expect(sql, contains('on public.notes using gin (search_vector)'));
      expect(sql, contains('on public.notes using gin (title gin_trgm_ops)'));
      expect(sql, contains('on public.notes using gin (content gin_trgm_ops)'));
    });

    test('exposes an owner-scoped search_notes RPC', () {
      expect(sql, contains('create or replace function public.search_notes'));
      expect(sql, contains('security invoker'));
      expect(sql, contains('n.user_id = auth.uid()'));
      expect(sql, contains('n.search_vector @@ q.tsq'));
      expect(sql, contains("n.title ilike '%' || q.pattern || '%'"));
      expect(sql, contains("n.content ilike '%' || q.pattern || '%'"));
      expect(
        sql,
        contains(
          'grant execute on function public.search_notes(text) '
          'to authenticated;',
        ),
      );
    });

    test('is additive only: no drops, deletes, or policy changes', () {
      final lower = sql.toLowerCase();
      expect(lower, isNot(contains('drop table')));
      expect(lower, isNot(contains('drop column')));
      expect(lower, isNot(contains('drop policy')));
      expect(lower, isNot(contains('delete from')));
      expect(lower, isNot(contains('truncate')));
    });
  });
}

/// In-memory [NoteRepository] whose [search] applies the same
/// [NoteSearch] term semantics the production fallback uses, scoped to
/// the owning user exactly like the `search_notes` RPC and RLS.
class _FakeNoteRepository implements NoteRepository {
  final Map<int, Note> _rows = <int, Note>{};
  int _nextId = 1;

  @override
  Future<Note> create({
    required String userId,
    required NoteDraft draft,
  }) async {
    final map = draft.toInsertMap(userId: userId);
    final now = DateTime.utc(2026, 12, 16);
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
    if (note == null || note.userId != userId) return null;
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
  Future<void> delete({required String userId, required int noteId}) async {
    final existing = await fetchById(userId: userId, noteId: noteId);
    if (existing != null) {
      _rows.remove(noteId);
    }
  }

  @override
  Stream<NoteRemoteChange> watchByUser({required String userId}) {
    return const Stream<NoteRemoteChange>.empty();
  }
}
