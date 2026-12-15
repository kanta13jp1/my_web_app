import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/note.dart';
import '../models/note_draft.dart';

/// Per-user CRUD for notes persisted in `public.notes` (Issue #6918).
///
/// Every operation is scoped to the owning user: reads filter by
/// `user_id`, updates and deletes match both the note id and `user_id`, and
/// inserts stamp the caller's `user_id`. Row level security on the table
/// enforces the same boundary on the server (`auth.uid() = user_id`), so a
/// note belonging to another user is invisible and immutable through this
/// repository even if an id is guessed.
abstract class NoteRepository {
  const NoteRepository();

  Future<List<Note>> fetchByUser({required String userId});

  Future<Note?> fetchById({required String userId, required int noteId});

  Future<Note> create({required String userId, required NoteDraft draft});

  Future<Note> update({
    required String userId,
    required int noteId,
    required NoteDraft draft,
  });

  Future<void> delete({required String userId, required int noteId});
}

class SupabaseNoteRepository implements NoteRepository {
  SupabaseNoteRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  static const String tableName = 'notes';
  static const int _pageSize = 1000;
  static const String selectColumns =
      'id,user_id,title,content,tags,parent_note_id,created_at,updated_at';

  final SupabaseClient _client;

  @override
  Future<List<Note>> fetchByUser({required String userId}) async {
    final normalizedUserId = _requiredUserId(userId);
    final notes = <Note>[];
    var offset = 0;
    while (true) {
      final rows = await _client
          .from(tableName)
          .select(selectColumns)
          .eq('user_id', normalizedUserId)
          .order('updated_at', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + _pageSize - 1);
      final page = rows as List;
      notes.addAll(
        page.whereType<Map>().map(
              (row) => Note.fromJson(row.cast<String, dynamic>()),
            ),
      );
      if (page.length < _pageSize) break;
      offset += page.length;
    }

    return List<Note>.unmodifiable(notes);
  }

  @override
  Future<Note?> fetchById({
    required String userId,
    required int noteId,
  }) async {
    final normalizedUserId = _requiredUserId(userId);
    final normalizedNoteId = _requiredNoteId(noteId);
    final row = await _client
        .from(tableName)
        .select(selectColumns)
        .eq('id', normalizedNoteId)
        .eq('user_id', normalizedUserId)
        .maybeSingle();
    if (row == null) {
      return null;
    }
    return Note.fromJson(row);
  }

  @override
  Future<Note> create({
    required String userId,
    required NoteDraft draft,
  }) async {
    final row = await _client
        .from(tableName)
        .insert(draft.toInsertMap(userId: userId))
        .select(selectColumns)
        .single();
    return Note.fromJson(row);
  }

  @override
  Future<Note> update({
    required String userId,
    required int noteId,
    required NoteDraft draft,
  }) async {
    final normalizedUserId = _requiredUserId(userId);
    final normalizedNoteId = _requiredNoteId(noteId);
    final row = await _client
        .from(tableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedNoteId)
        .eq('user_id', normalizedUserId)
        .select(selectColumns)
        .maybeSingle();
    if (row == null) {
      throw StateError('Note not found');
    }
    return Note.fromJson(row);
  }

  @override
  Future<void> delete({required String userId, required int noteId}) async {
    final normalizedUserId = _requiredUserId(userId);
    final normalizedNoteId = _requiredNoteId(noteId);
    await _client
        .from(tableName)
        .delete()
        .eq('id', normalizedNoteId)
        .eq('user_id', normalizedUserId);
  }
}

String _requiredUserId(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty) {
    throw ArgumentError.value(value, 'userId', 'must not be empty');
  }
  return normalized;
}

int _requiredNoteId(int value) {
  if (value <= 0) {
    throw ArgumentError.value(value, 'noteId', 'must be positive');
  }
  return value;
}
