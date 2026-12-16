import '../models/note.dart';

/// Client-side note search semantics (Issue #6921).
///
/// This matcher is the graceful-degradation path used when the
/// server-side full-text search (`public.search_notes`, backed by the
/// generated `search_vector` tsvector column and pg_trgm indexes) is
/// not available yet — for example before the migration has been
/// applied by a release deploy. It mirrors the server behaviour that
/// matters to the user: every whitespace-separated term must appear,
/// case-insensitively, in the note's title or body. Substring matching
/// is deliberate: Postgres has no Japanese morphological segmenter in
/// the 'simple' text-search config, so partial Japanese phrases only
/// match through substring (trigram/ILIKE) search, on the server and
/// here alike.
class NoteSearch {
  const NoteSearch._();

  /// Splits [query] into lower-cased search terms.
  static List<String> terms(String query) {
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((term) => term.trim())
        .where((term) => term.isNotEmpty)
        .toList(growable: false);
  }

  /// Whether [note] matches [query]: every term must be a substring of
  /// the title or the body. An empty query matches every note.
  static bool matches(Note note, String query) {
    final searchTerms = terms(query);
    if (searchTerms.isEmpty) return true;
    final title = note.title.toLowerCase();
    final content = note.content.toLowerCase();
    return searchTerms.every(
      (term) => title.contains(term) || content.contains(term),
    );
  }

  /// The subset of [notes] matching [query], preserving input order.
  static List<Note> filter(Iterable<Note> notes, String query) {
    return notes.where((note) => matches(note, query)).toList();
  }
}
