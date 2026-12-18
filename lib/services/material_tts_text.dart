/// Pure text preparation for material TTS playback (Issue #6935).
///
/// AI University material bodies are Markdown. Reading raw Markdown aloud
/// would pronounce the markup symbols, so [materialTtsPlainText] strips the
/// syntax while keeping the wording, and [materialTtsChunks] splits the
/// result into chunks short enough for both the `ai-hub` `voice.tts`
/// endpoint and the Web Speech API, which degrade on very long input.
library;

/// Default maximum number of characters per TTS chunk.
const int kMaterialTtsChunkMaxChars = 180;

/// Builds the speech text for one material item: the title first, then the
/// plain-text body, so listeners hear what the material is about before
/// the body starts.
String materialTtsSpeechText({required String title, required String body}) {
  final plainTitle = materialTtsPlainText(title);
  final plainBody = materialTtsPlainText(body);
  if (plainTitle.isEmpty) return plainBody;
  if (plainBody.isEmpty) return plainTitle;
  return '$plainTitle。$plainBody';
}

/// Converts Markdown (or plain text) into speakable plain text.
String materialTtsPlainText(String source) {
  var text = source;
  // Fenced code blocks: drop the fence lines, keep the code text itself.
  text = text.replaceAll(RegExp(r'```[a-zA-Z0-9_-]*'), ' ');
  // Images keep their alt text; links keep their label.
  text = text.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\([^)]*\)'),
    (m) => m.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\([^)]*\)'),
    (m) => m.group(1) ?? '',
  );
  // Table separator rows such as | --- | --- | carry no spoken content.
  text = text.replaceAll(
    RegExp(r'^\s*\|?[\s:|-]+\|[\s:|-]*$', multiLine: true),
    ' ',
  );
  // Remaining table cell separators become pauses.
  text = text.replaceAll('|', '、');
  // HTML tags are not spoken.
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  // Heading, blockquote and list markers at line starts.
  text = text.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s{0,3}>\s?', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s*\d+[.)]\s+', multiLine: true), '');
  // Horizontal rules.
  text = text.replaceAll(
    RegExp(r'^\s*(-{3,}|_{3,}|\*{3,})\s*$', multiLine: true),
    ' ',
  );
  // Emphasis and inline-code markers.
  text = text.replaceAll('**', '');
  text = text.replaceAll('__', '');
  text = text.replaceAll('~~', '');
  text = text.replaceAll('*', '');
  text = text.replaceAll('`', '');
  // Collapse repeated cell separators and all whitespace runs.
  text = text.replaceAll(RegExp(r'、(\s*、)+'), '、');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceAll(RegExp(r'^、+\s*'), '');
  return text;
}

/// Splits [text] into chunks of at most [maxChars] characters, preferring
/// sentence boundaries (。！？.!?) so playback does not cut mid-sentence.
/// A single sentence longer than [maxChars] is hard-split, preferring a
/// 、 or space boundary in the latter half of the window.
List<String> materialTtsChunks(
  String text, {
  int maxChars = kMaterialTtsChunkMaxChars,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];
  final limit = maxChars < 1 ? 1 : maxChars;

  final sentences = <String>[];
  final sentencePattern = RegExp(r'[^。！？.!?]+[。！？.!?]*');
  for (final match in sentencePattern.allMatches(trimmed)) {
    final sentence = match.group(0)!.trim();
    if (sentence.isNotEmpty) sentences.add(sentence);
  }
  if (sentences.isEmpty) sentences.add(trimmed);

  final chunks = <String>[];
  var current = '';
  void flush() {
    if (current.isNotEmpty) {
      chunks.add(current);
      current = '';
    }
  }

  for (final sentence in sentences) {
    if (sentence.length > limit) {
      flush();
      var rest = sentence;
      while (rest.length > limit) {
        var cut = limit;
        final window = rest.substring(0, limit);
        final comma = window.lastIndexOf('、');
        final space = window.lastIndexOf(' ');
        if (comma > limit ~/ 2) {
          cut = comma + 1;
        } else if (space > limit ~/ 2) {
          cut = space + 1;
        }
        chunks.add(rest.substring(0, cut).trim());
        rest = rest.substring(cut).trim();
      }
      if (rest.isNotEmpty) current = rest;
      continue;
    }
    if (current.isEmpty) {
      current = sentence;
    } else if (current.length + 1 + sentence.length <= limit) {
      current = '$current $sentence';
    } else {
      flush();
      current = sentence;
    }
  }
  flush();
  return chunks;
}
