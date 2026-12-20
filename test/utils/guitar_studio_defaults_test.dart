import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/utils/guitar_studio_defaults.dart';

void main() {
  test('provides expected presets, tunings, and 15 chord definitions', () {
    expect(kDefaultGuitarPresets.length, 8);
    expect(kDefaultGuitarTunings.length, 4);
    expect(kDefaultGuitarChordNames.length, 15);
    expect(
      kDefaultGuitarChordNames,
      containsAll(<String>['C', 'G', 'Am', 'Em', 'Cmaj7', 'Fmaj7']),
    );
  });

  test('buildDefaultGuitarChordDetail returns diagram payload for valid chord',
      () {
    final detail = buildDefaultGuitarChordDetail('C');
    expect(detail, isNotNull);
    expect(detail!['chord'], 'C');
    expect(detail['frets'], <int>[0, 3, 2, 0, 1, 0]);
    expect(detail['fingers'], 'x32010');
    expect(detail['stringNames'], <String>['E', 'A', 'D', 'G', 'B', 'e']);
  });

  test('buildDefaultGuitarChordDetail returns null for unknown chord', () {
    expect(buildDefaultGuitarChordDetail('UnknownChord'), isNull);
  });
}
