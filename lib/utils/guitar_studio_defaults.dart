const List<String> kDefaultGuitarPresets = <String>[
  'acoustic_fingerpicking',
  'rock_rhythm',
  'blues_lead',
  'jazz_clean',
  'metal_heavy',
  'classical',
  'funk_rhythm',
  'ambient',
];

const List<String> kDefaultGuitarTunings = <String>[
  'standard',
  'drop_d',
  'open_g',
  'open_d',
];

const List<String> kDefaultGuitarStringNames = <String>[
  'E',
  'A',
  'D',
  'G',
  'B',
  'e',
];

const Map<String, Map<String, Object>> kDefaultGuitarChordLibrary =
    <String, Map<String, Object>>{
  'C': <String, Object>{
    'frets': <int>[0, 3, 2, 0, 1, 0],
    'fingers': 'x32010',
  },
  'D': <String, Object>{
    'frets': <int>[-1, -1, 0, 2, 3, 2],
    'fingers': 'xx0232',
  },
  'E': <String, Object>{
    'frets': <int>[0, 2, 2, 1, 0, 0],
    'fingers': '022100',
  },
  'F': <String, Object>{
    'frets': <int>[1, 3, 3, 2, 1, 1],
    'fingers': '133211',
  },
  'G': <String, Object>{
    'frets': <int>[3, 2, 0, 0, 0, 3],
    'fingers': '320003',
  },
  'A': <String, Object>{
    'frets': <int>[0, 0, 2, 2, 2, 0],
    'fingers': '002220',
  },
  'B': <String, Object>{
    'frets': <int>[-1, 2, 4, 4, 4, 2],
    'fingers': 'x24442',
  },
  'Am': <String, Object>{
    'frets': <int>[0, 0, 2, 2, 1, 0],
    'fingers': '002210',
  },
  'Em': <String, Object>{
    'frets': <int>[0, 2, 2, 0, 0, 0],
    'fingers': '022000',
  },
  'Dm': <String, Object>{
    'frets': <int>[-1, -1, 0, 2, 3, 1],
    'fingers': 'xx0231',
  },
  'C7': <String, Object>{
    'frets': <int>[0, 3, 2, 3, 1, 0],
    'fingers': '032310',
  },
  'G7': <String, Object>{
    'frets': <int>[3, 2, 0, 0, 0, 1],
    'fingers': '320001',
  },
  'A7': <String, Object>{
    'frets': <int>[0, 0, 2, 0, 2, 0],
    'fingers': '002020',
  },
  'Cmaj7': <String, Object>{
    'frets': <int>[0, 3, 2, 0, 0, 0],
    'fingers': '032000',
  },
  'Fmaj7': <String, Object>{
    'frets': <int>[1, 3, 3, 2, 1, 0],
    'fingers': '133210',
  },
};

List<String> get kDefaultGuitarChordNames =>
    kDefaultGuitarChordLibrary.keys.toList(growable: false);

Map<String, dynamic>? buildDefaultGuitarChordDetail(String chordName) {
  final entry = kDefaultGuitarChordLibrary[chordName];
  if (entry == null) return null;
  final rawFrets = entry['frets'] as List<int>;
  final fingers = entry['fingers'] as String;
  return <String, dynamic>{
    'chord': chordName,
    'frets': List<int>.of(rawFrets),
    'fingers': fingers,
    'stringNames': List<String>.of(kDefaultGuitarStringNames),
  };
}
