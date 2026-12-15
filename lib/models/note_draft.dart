import '../services/note_tag_service.dart';

/// Editable fields of a note, used for create and update calls through
/// the note repository. Identity, ownership, and timestamps are managed by the
/// server (`id`, `user_id`, `created_at`, `updated_at` are never part of an
/// update payload).
class NoteDraft {
  const NoteDraft({
    this.title = '',
    this.content = '',
    this.tags = const <String>[],
    this.parentNoteId,
  });

  final String title;
  final String content;
  final List<String> tags;
  final int? parentNoteId;

  /// Tags in the canonical storage form (trimmed, de-duplicated), matching
  /// how [Note.fromJson] reads them back.
  List<String> get normalizedTags => NoteTagService.normalize(tags);

  Map<String, dynamic> toInsertMap({required String userId}) {
    if (userId.trim().isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'must not be empty');
    }
    return <String, dynamic>{'user_id': userId.trim(), ...toUpdateMap()};
  }

  Map<String, dynamic> toUpdateMap() {
    return <String, dynamic>{
      'title': title,
      'content': content,
      'tags': normalizedTags,
      'parent_note_id': parentNoteId,
    };
  }
}
