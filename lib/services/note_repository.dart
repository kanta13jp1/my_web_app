import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/note.dart';
import '../models/note_draft.dart';
import 'note_search.dart';

/// Thrown when an optimistic-concurrency update detects that the server
/// copy of a note changed after the caller loaded it (Issue #6920).
///
/// The conflicting server version is carried in [serverNote] so the UI can
/// offer a deterministic resolution (keep the local edit as a new copy, or
/// load the server version) instead of silently overwriting either side.
/// When the note no longer exists on the server, [serverNote] is null.
class NoteConflictException implements Exception {
  const NoteConflictException({required this.noteId, this.serverNote});

  final int noteId;
  final Note? serverNote;

  @override
  String toString() => 'NoteConflictException(noteId: $noteId)';
}

/// Kind of a remote change observed through realtime sync (Issue #6920).
enum NoteChangeType { inserted, updated, deleted }

/// A change to one of the user's notes made on another device (or another
/// tab), delivered by [NoteRepository.watchByUser].
class NoteRemoteChange {
  const NoteRemoteChange({required this.type, this.noteId});

  final NoteChangeType type;
  final int? noteId;
}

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

  /// Full-text search over the user's note titles and bodies
  /// (Issue #6921). An empty [query] returns the same result as
  /// [fetchByUser].
  Future<List<Note>> search({required String userId, required String query});

  Future<Note?> fetchById({required String userId, required int noteId});

  Future<Note> create({required String userId, required NoteDraft draft});

  Future<Note> update({
    required String userId,
    required int noteId,
    required NoteDraft draft,
  });

  /// Optimistic-concurrency update (Issue #6920).
  ///
  /// Applies [draft] only when the server row's `updated_at` still equals
  /// [expectedUpdatedAt] — the value the caller saw when it loaded the
  /// note. If another device saved first, throws [NoteConflictException]
  /// carrying the current server copy and leaves the server row untouched,
  /// so simultaneous edits on two devices can never silently destroy each
  /// other. Throws [StateError] when the note does not exist for the user.
  Future<Note> updateIfUnchanged({
    required String userId,
    required int noteId,
    required NoteDraft draft,
    required DateTime expectedUpdatedAt,
  });

  Future<void> delete({required String userId, required int noteId});

  /// Realtime stream of this user's note changes (Issue #6920).
  ///
  /// Emits a [NoteRemoteChange] for every insert/update/delete of the
  /// user's notes, including changes made on other devices. Implementations
  /// must degrade gracefully: when realtime is unavailable the stream
  /// simply never emits (or closes) and callers keep working with manual
  /// refreshes — it must never throw into the caller.
  Stream<NoteRemoteChange> watchByUser({required String userId});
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
  Future<List<Note>> search({
    required String userId,
    required String query,
  }) async {
    final normalizedUserId = _requiredUserId(userId);
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) {
      return fetchByUser(userId: normalizedUserId);
    }
    try {
      // Server-side full-text search: the `search_notes` RPC matches
      // the generated `search_vector` tsvector column and falls back
      // to pg_trgm-backed substring matching for partial Japanese
      // phrases (see the #6921 migration). The RPC only ever returns
      // the caller's own notes; the user filter below is defence in
      // depth on top of it and of RLS.
      final rows = await _client.rpc(
        'search_notes',
        params: <String, dynamic>{'p_query': normalizedQuery},
      );
      final page = rows as List;
      return List<Note>.unmodifiable(
        page
            .whereType<Map>()
            .map((row) => Note.fromJson(row.cast<String, dynamic>()))
            .where((note) => note.userId == normalizedUserId),
      );
    } on PostgrestException {
      // Graceful degradation: the migration that creates the RPC is
      // applied by the next release deploy. Until it is present (or if
      // the call otherwise fails at the PostgREST layer), search the
      // already owner-scoped full list client-side with the same
      // term semantics instead of failing the search outright.
      final notes = await fetchByUser(userId: normalizedUserId);
      return List<Note>.unmodifiable(NoteSearch.filter(notes, normalizedQuery));
    }
  }

  @override
  Future<Note?> fetchById({required String userId, required int noteId}) async {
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
  Future<Note> updateIfUnchanged({
    required String userId,
    required int noteId,
    required NoteDraft draft,
    required DateTime expectedUpdatedAt,
  }) async {
    final normalizedUserId = _requiredUserId(userId);
    final normalizedNoteId = _requiredNoteId(noteId);
    // The guard compares the exact instant the caller loaded. Postgres
    // parses the ISO-8601 literal as timestamptz, so the comparison is by
    // instant regardless of the offset notation the client received.
    final row = await _client
        .from(tableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedNoteId)
        .eq('user_id', normalizedUserId)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select(selectColumns)
        .maybeSingle();
    if (row != null) {
      return Note.fromJson(row);
    }
    // No row matched: either the note is gone for this user, or its
    // updated_at moved since load. Fetch the current copy to tell the two
    // apart and to hand the caller the winning version.
    final serverNote = await fetchById(
      userId: normalizedUserId,
      noteId: normalizedNoteId,
    );
    if (serverNote == null) {
      throw StateError('Note not found');
    }
    throw NoteConflictException(
      noteId: normalizedNoteId,
      serverNote: serverNote,
    );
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

  @override
  Stream<NoteRemoteChange> watchByUser({required String userId}) {
    final normalizedUserId = _requiredUserId(userId);
    late StreamController<NoteRemoteChange> controller;
    RealtimeChannel? channel;
    controller = StreamController<NoteRemoteChange>(
      onListen: () {
        try {
          channel = _client
              .channel('notes-sync-$normalizedUserId')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: tableName,
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'user_id',
                  value: normalizedUserId,
                ),
                callback: (payload) {
                  if (controller.isClosed) return;
                  controller.add(
                    NoteRemoteChange(
                      type: switch (payload.eventType) {
                        PostgresChangeEvent.insert => NoteChangeType.inserted,
                        PostgresChangeEvent.update => NoteChangeType.updated,
                        PostgresChangeEvent.delete => NoteChangeType.deleted,
                        _ => NoteChangeType.updated,
                      },
                      noteId: _payloadNoteId(payload),
                    ),
                  );
                },
              )
              .subscribe();
        } catch (_) {
          // Realtime is additive: if the channel cannot be opened (for
          // example the notes table is not in the realtime publication
          // yet), close quietly so callers fall back to manual refresh.
          unawaited(controller.close());
        }
      },
      onCancel: () async {
        final active = channel;
        channel = null;
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } catch (_) {
            // Best-effort teardown; a failed unsubscribe must not surface.
          }
        }
      },
    );
    return controller.stream;
  }

  static int? _payloadNoteId(PostgresChangePayload payload) {
    final record =
        payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
    final raw = record['id'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return raw == null ? null : int.tryParse(raw.toString());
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
