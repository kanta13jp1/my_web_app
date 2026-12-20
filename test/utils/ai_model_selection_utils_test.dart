import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/utils/ai_model_selection_utils.dart';

void main() {
  group('filterSelectableGoogleChatModels', () {
    test('excludes tts, embedding, non-google, and non-generateContent models',
        () {
      final filtered = filterSelectableGoogleChatModels(<dynamic>[
        <String, dynamic>{
          'provider': 'google',
          'name': 'gemini-2.5-flash',
          'supportedGenerationMethods': <String>['generateContent'],
        },
        <String, dynamic>{
          'provider': 'google',
          'name': 'gemini-2.5-flash-preview-tts',
          'supportedGenerationMethods': <String>['generateContent'],
        },
        <String, dynamic>{
          'provider': 'google',
          'name': 'text-embedding-004',
          'supportedGenerationMethods': <String>['generateContent'],
        },
        <String, dynamic>{
          'provider': 'google',
          'name': 'gemini-embedding-exp',
          'supportedGenerationMethods': <String>['embedContent'],
        },
        <String, dynamic>{
          'provider': 'openai',
          'name': 'gpt-4o-mini',
          'supportedGenerationMethods': <String>['generateContent'],
        },
        <String, dynamic>{
          'provider': 'google',
          'name': '  ',
          'supportedGenerationMethods': <String>['generateContent'],
        },
      ]);

      expect(filtered, hasLength(1));
      expect(filtered.first['name'], 'gemini-2.5-flash');
      expect(filtered.first['methods'], <String>['generateContent']);
    });
  });

  group('resolveSelectedMeetingModel', () {
    test('preserves valid fetched or daily-report fallback model names', () {
      expect(
        resolveSelectedMeetingModel(
          'gemini-2.5-flash',
          fallbackModel: 'claude-sonnet-4-6',
        ),
        'gemini-2.5-flash',
      );
      expect(
        resolveSelectedMeetingModel(
          '  gemini-4-hydrogen  ',
          fallbackModel: 'claude-sonnet-4-6',
        ),
        'gemini-4-hydrogen',
      );
    });

    test('falls back when model name is empty or excluded', () {
      expect(
        resolveSelectedMeetingModel(
          null,
          fallbackModel: 'claude-sonnet-4-6',
        ),
        'claude-sonnet-4-6',
      );
      expect(
        resolveSelectedMeetingModel(
          '   ',
          fallbackModel: 'claude-sonnet-4-6',
        ),
        'claude-sonnet-4-6',
      );
      expect(
        resolveSelectedMeetingModel(
          'gemini-2.5-flash-preview-tts',
          fallbackModel: 'claude-sonnet-4-6',
        ),
        'claude-sonnet-4-6',
      );
      expect(
        resolveSelectedMeetingModel(
          'text-embedding-004',
          fallbackModel: 'claude-sonnet-4-6',
        ),
        'claude-sonnet-4-6',
      );
    });
  });
}
