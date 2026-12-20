const List<String> _excludedChatModelFragments = <String>[
  'tts',
  'embedding',
];

bool isExcludedChatModelName(String modelName) {
  final normalized = modelName.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  for (final fragment in _excludedChatModelFragments) {
    if (normalized.contains(fragment)) {
      return true;
    }
  }
  return false;
}

List<Map<String, dynamic>> filterSelectableGoogleChatModels(
  List<dynamic> rawModels,
) {
  return rawModels
      .whereType<Map>()
      .map((model) => Map<String, dynamic>.from(model))
      .where((model) => model['provider'] == 'google')
      .where((model) {
        final methods = model['supportedGenerationMethods'];
        return methods is List && methods.contains('generateContent');
      })
      .map<Map<String, dynamic>>(
        (model) => <String, dynamic>{
          'name': model['name']?.toString() ?? '',
          'methods': List<String>.from(
            model['supportedGenerationMethods'] as List,
          ),
        },
      )
      .where((model) => !isExcludedChatModelName(model['name'] as String))
      .toList();
}

String resolveSelectedMeetingModel(
  String? savedModel, {
  required String fallbackModel,
}) {
  final trimmed = savedModel?.trim() ?? '';
  if (trimmed.isEmpty || isExcludedChatModelName(trimmed)) {
    return fallbackModel;
  }
  return trimmed;
}
