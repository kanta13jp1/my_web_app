import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AI University voice page allows public question load for guests', () {
    final source = File(
      'lib/pages/ai_university_voice_page.dart',
    ).readAsStringSync();

    final loadStart = source.indexOf('Future<void> _loadQuestion()');
    final playStart = source.indexOf('Future<void> _playTts(');
    expect(loadStart, greaterThanOrEqualTo(0));
    expect(playStart, greaterThan(loadStart));

    final loadBody = source.substring(loadStart, playStart);
    expect(
      loadBody,
      isNot(contains("setState(() => _questionText = 'ログインが必要です')")),
    );

    final submitStart = source.indexOf('Future<void> _submitAnswer(');
    final playBody = source.substring(playStart, submitStart);
    expect(playBody, contains('if (_supabase.auth.currentUser == null)'));
    expect(playBody, contains('_speakViaWebSpeech(text);'));

    expect(source, contains("Key('ai_university_voice_guest_banner')"));
    expect(source, contains("pushNamed('/login')"));
  });
}
