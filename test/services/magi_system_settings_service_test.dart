import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/magi_system_settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('loads defaults and builds ai-assistant payload', () async {
    const service = MagiSystemSettingsService();

    final settings = await service.loadSettings();
    final payload = await service.buildAiAssistantPayload(
      baseBody: <String, dynamic>{
        'action': 'improve',
        'content': 'focus on the essential point',
      },
    );

    expect(settings.enabled, isTrue);
    expect(settings.melchiorModel, MagiSystemSettings.defaultMelchiorModel);
    expect(settings.balthasarModel, MagiSystemSettings.defaultBalthasarModel);
    expect(payload['useMagi'], isTrue);
    expect(payload['melchiorModel'], MagiSystemSettings.defaultMelchiorModel);
    expect(payload['balthasarModel'], MagiSystemSettings.defaultBalthasarModel);
    expect(payload['casperModel'], MagiSystemSettings.defaultCasperModel);
    expect(payload['synthesisModel'], MagiSystemSettings.defaultSynthesisModel);
  });

  test('defaults every MAGI role to gemini-4-hydrogen', () async {
    const service = MagiSystemSettingsService();

    final settings = await service.loadSettings();

    expect(MagiSystemSettings.defaultMelchiorModel, 'gemini-4-hydrogen');
    expect(MagiSystemSettings.defaultBalthasarModel, 'gemini-4-hydrogen');
    expect(MagiSystemSettings.defaultCasperModel, 'gemini-4-hydrogen');
    expect(MagiSystemSettings.defaultSynthesisModel, 'gemini-4-hydrogen');
    for (final role in MagiNodeRole.values) {
      expect(settings.modelFor(role), 'gemini-4-hydrogen');
    }
  });

  test('keeps previously saved user models instead of the new defaults',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'magi_system_melchior_model_v1': 'gpt-4o-mini',
      'magi_system_balthasar_model_v1': 'claude-sonnet-4-6',
    });
    const service = MagiSystemSettingsService();

    final settings = await service.loadSettings();

    expect(settings.melchiorModel, 'gpt-4o-mini');
    expect(settings.balthasarModel, 'claude-sonnet-4-6');
    expect(settings.casperModel, 'gemini-4-hydrogen');
    expect(settings.synthesisModel, 'gemini-4-hydrogen');
  });

  test('persists enabled state and node model overrides', () async {
    const service = MagiSystemSettingsService();

    await service.saveEnabled(false);
    await service.saveNodeModel(MagiNodeRole.melchior, 'gpt-5.4');

    final settings = await service.loadSettings();
    final payload = await service.buildAiAssistantPayload(
      baseBody: <String, dynamic>{'action': 'summarize'},
    );

    expect(settings.enabled, isFalse);
    expect(settings.melchiorModel, 'gpt-5.4');
    expect(payload, containsPair('useMagi', false));
    expect(payload.containsKey('melchiorModel'), isFalse);
  });
}
