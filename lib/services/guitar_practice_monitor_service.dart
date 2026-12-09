enum GuitarPracticeMonitorStatus { goalMet, inProgress, notStartedToday }

class GuitarPracticeGoal {
  const GuitarPracticeGoal({
    this.dailyTargetMinutes = 15,
    this.weeklyTargetDays = 5,
    this.currentSongTitle = '',
    this.targetBpm = 100,
  });

  final int dailyTargetMinutes;
  final int weeklyTargetDays;
  final String currentSongTitle;
  final int targetBpm;

  factory GuitarPracticeGoal.fromMap(final Map<String, dynamic> map) {
    final int daily =
        _parseInt(map['dailyTargetMinutes'] ?? map['daily_target_minutes']) ??
        15;
    final int weekly =
        _parseInt(map['weeklyTargetDays'] ?? map['weekly_target_days']) ?? 5;
    final int bpm = _parseInt(map['targetBpm'] ?? map['target_bpm']) ?? 100;
    final String song =
        (map['currentSongTitle'] ?? map['current_song_title'] ?? '')
            .toString()
            .trim();
    return GuitarPracticeGoal(
      dailyTargetMinutes: daily.clamp(1, 360),
      weeklyTargetDays: weekly.clamp(1, 7),
      currentSongTitle: song,
      targetBpm: bpm.clamp(30, 300),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'dailyTargetMinutes': dailyTargetMinutes,
      'weeklyTargetDays': weeklyTargetDays,
      'currentSongTitle': currentSongTitle,
      'targetBpm': targetBpm,
    };
  }

  GuitarPracticeGoal copyWith({
    final int? dailyTargetMinutes,
    final int? weeklyTargetDays,
    final String? currentSongTitle,
    final int? targetBpm,
  }) {
    return GuitarPracticeGoal(
      dailyTargetMinutes: dailyTargetMinutes ?? this.dailyTargetMinutes,
      weeklyTargetDays: weeklyTargetDays ?? this.weeklyTargetDays,
      currentSongTitle: currentSongTitle ?? this.currentSongTitle,
      targetBpm: targetBpm ?? this.targetBpm,
    );
  }
}

class GuitarPracticeSession {
  const GuitarPracticeSession({
    required this.id,
    required this.practicedOn,
    required this.durationMinutes,
    this.bpm = 80,
    this.songTitle = '',
    this.focusArea = 'metronome',
    this.preset = 'acoustic_fingerpicking',
    this.completedDrills = const <String>[],
    this.notes,
    this.recordingId,
    this.createdAt,
  });

  final String id;
  final String practicedOn;
  final int durationMinutes;
  final int bpm;
  final String songTitle;
  final String focusArea;
  final String preset;
  final List<String> completedDrills;
  final String? notes;
  final String? recordingId;
  final DateTime? createdAt;

  factory GuitarPracticeSession.fromMap(final Map<String, dynamic> map) {
    final String rawPracticedOn =
        (map['practicedOn'] ?? map['practiced_on'] ?? '').toString().trim();
    final DateTime? parsedCreatedAt = _parseDateTime(
      map['createdAt'] ?? map['created_at'] ?? map['practicedAt'],
    );
    final String normalizedDate = _normalizeDateKey(
      rawPracticedOn,
      fallback: parsedCreatedAt,
    );
    final int? minsDirect = _parseInt(
      map['durationMinutes'] ?? map['duration_minutes'],
    );
    final int? secsDirect = _parseInt(
      map['durationSeconds'] ?? map['duration_seconds'],
    );
    final int minutes = minsDirect != null
        ? minsDirect.clamp(1, 600)
        : secsDirect != null && secsDirect > 0
        ? ((secsDirect / 60).ceil()).clamp(1, 600)
        : 1;
    final int bpmVal = (_parseInt(map['bpm']) ?? 80).clamp(30, 300);
    final List<String> drills = _parseStringList(
      map['completedDrills'] ?? map['completed_drills'] ?? map['exercises'],
    );
    final String? recId = _normalizeNullableString(
      map['recordingId'] ?? map['recording_id'],
    );
    return GuitarPracticeSession(
      id: (map['id'] ?? '').toString(),
      practicedOn: normalizedDate,
      durationMinutes: minutes,
      bpm: bpmVal,
      songTitle: (map['songTitle'] ?? map['song_title'] ?? '')
          .toString()
          .trim(),
      focusArea:
          _normalizeNullableString(map['focusArea'] ?? map['focus_area']) ??
          'metronome',
      preset:
          _normalizeNullableString(map['preset']) ?? 'acoustic_fingerpicking',
      completedDrills: drills,
      notes: _normalizeNullableString(map['notes']),
      recordingId: recId,
      createdAt: parsedCreatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'practicedOn': practicedOn,
      'durationMinutes': durationMinutes,
      'bpm': bpm,
      'songTitle': songTitle,
      'focusArea': focusArea,
      'preset': preset,
      'completedDrills': completedDrills,
      if (notes != null) 'notes': notes,
      if (recordingId != null) 'recordingId': recordingId,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    };
  }
}

class GuitarPracticeDrill {
  const GuitarPracticeDrill({
    required this.id,
    required this.title,
    required this.description,
    required this.minutes,
    required this.focusArea,
  });

  final String id;
  final String title;
  final String description;
  final int minutes;
  final String focusArea;
}

class GuitarPracticeDayBucket {
  const GuitarPracticeDayBucket({
    required this.dateKey,
    required this.totalMinutes,
    required this.sessionCount,
    required this.recordingCount,
    required this.goalMet,
  });

  final String dateKey;
  final int totalMinutes;
  final int sessionCount;
  final int recordingCount;
  final bool goalMet;
}

class GuitarPracticeMonitorSummary {
  const GuitarPracticeMonitorSummary({
    required this.todayDateKey,
    required this.todayMinutes,
    required this.dailyTargetMinutes,
    required this.dailyGoalMet,
    required this.todayPracticeSessions,
    required this.todayRecordings,
    required this.todayPublicClips,
    required this.weeklyPracticedDays,
    required this.weeklyTargetDays,
    required this.streakDays,
    required this.totalPracticeMinutes,
    required this.totalPracticeSessions,
    required this.totalRecordings,
    required this.publicRecordings,
    required this.totalPlays,
    required this.totalLikes,
    required this.latestPracticedDateKey,
    required this.latestRecordedDateKey,
    required this.status,
    required this.nextActionText,
    required this.last7Days,
  });

  final String todayDateKey;
  final int todayMinutes;
  final int dailyTargetMinutes;
  final bool dailyGoalMet;
  final int todayPracticeSessions;
  final int todayRecordings;
  final int todayPublicClips;
  final int weeklyPracticedDays;
  final int weeklyTargetDays;
  final int streakDays;
  final int totalPracticeMinutes;
  final int totalPracticeSessions;
  final int totalRecordings;
  final int publicRecordings;
  final int totalPlays;
  final int totalLikes;
  final String? latestPracticedDateKey;
  final String? latestRecordedDateKey;
  final GuitarPracticeMonitorStatus status;
  final String nextActionText;
  final List<GuitarPracticeDayBucket> last7Days;

  double get dailyProgressRatio {
    if (dailyTargetMinutes <= 0) return 1.0;
    return (todayMinutes / dailyTargetMinutes).clamp(0.0, 1.0);
  }
}

class GuitarPracticeMonitorService {
  const GuitarPracticeMonitorService._();

  static const Duration _jstOffset = Duration(hours: 9);

  static String toJstDateKey(final DateTime dateTime) {
    final DateTime jst = dateTime.toUtc().add(_jstOffset);
    final String y = jst.year.toString().padLeft(4, '0');
    final String m = jst.month.toString().padLeft(2, '0');
    final String d = jst.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static List<GuitarPracticeDrill> defaultDailyDrills(
    final GuitarPracticeGoal goal,
  ) {
    final String songLabel = goal.currentSongTitle.isNotEmpty
        ? '「${goal.currentSongTitle}」'
        : '課題曲フレーズ';
    return <GuitarPracticeDrill>[
      GuitarPracticeDrill(
        id: 'drill_metronome',
        title: 'メトロノーム基礎 (BPM ${goal.targetBpm} 目安)',
        description: 'テンポを合わせてコードチェンジ・ピッキングの粒立ちを安定させる',
        minutes: 5,
        focusArea: 'metronome',
      ),
      GuitarPracticeDrill(
        id: 'drill_song_passage',
        title: '$songLabel の重点小節練習',
        description: '苦手な小節をゆっくり切り出してノーミスで3回通す',
        minutes: 10,
        focusArea: 'song_runthrough',
      ),
      const GuitarPracticeDrill(
        id: 'drill_take_recording',
        title: '1テイク録音チェック',
        description: '録音タブで1本録って客観的にリズムと音量を確認する',
        minutes: 3,
        focusArea: 'recording_take',
      ),
    ];
  }

  static GuitarPracticeMonitorSummary buildSummary({
    required final List<GuitarPracticeSession> sessions,
    required final List<Map<String, dynamic>> recordings,
    required final GuitarPracticeGoal goal,
    final DateTime? referenceNowUtc,
  }) {
    final DateTime nowUtc = (referenceNowUtc ?? DateTime.now()).toUtc();
    final DateTime todayJstDate = _jstCalendarDate(nowUtc);
    final String todayKey = _formatYmd(todayJstDate);

    final Map<String, int> sessionMinutesByDay = <String, int>{};
    final Map<String, int> sessionCountByDay = <String, int>{};
    final Set<String> linkedRecordingIds = <String>{};
    int totalSessionMinutes = 0;

    for (final GuitarPracticeSession session in sessions) {
      if (session.practicedOn.isEmpty) continue;
      final int mins = session.durationMinutes.clamp(0, 600);
      totalSessionMinutes += mins;
      sessionMinutesByDay[session.practicedOn] =
          (sessionMinutesByDay[session.practicedOn] ?? 0) + mins;
      sessionCountByDay[session.practicedOn] =
          (sessionCountByDay[session.practicedOn] ?? 0) + 1;
      if (session.recordingId != null && session.recordingId!.isNotEmpty) {
        linkedRecordingIds.add(session.recordingId!);
      }
    }

    final Map<String, int> recordingMinutesByDay = <String, int>{};
    final Map<String, int> recordingCountByDay = <String, int>{};
    int totalRecordingMinutes = 0;
    int publicRecordings = 0;
    int todayPublicClips = 0;
    int totalPlays = 0;
    int totalLikes = 0;
    String? latestRecordedDateKey;

    for (final Map<String, dynamic> rec in recordings) {
      final String recId = (rec['recordingId'] ?? rec['id'] ?? '')
          .toString()
          .trim();
      final DateTime? createdAt = _parseDateTime(
        rec['createdAt'] ?? rec['created_at'],
      );
      final String? dateKey = createdAt != null
          ? toJstDateKey(createdAt)
          : null;
      final int durationSeconds =
          _parseInt(rec['durationSeconds'] ?? rec['duration_seconds']) ?? 0;
      final int recMinutes = durationSeconds > 0
          ? (durationSeconds / 60).round()
          : 0;
      final bool isLinked =
          recId.isNotEmpty && linkedRecordingIds.contains(recId);
      if (!isLinked) {
        totalRecordingMinutes += recMinutes;
      }

      final bool isPublic = rec['isPublic'] == true || rec['is_public'] == true;
      if (isPublic) {
        publicRecordings += 1;
      }
      totalPlays += _parseInt(rec['plays']) ?? 0;
      totalLikes += _parseInt(rec['likes']) ?? 0;

      if (dateKey != null) {
        recordingCountByDay[dateKey] = (recordingCountByDay[dateKey] ?? 0) + 1;
        if (!isLinked) {
          recordingMinutesByDay[dateKey] =
              (recordingMinutesByDay[dateKey] ?? 0) + recMinutes;
        }
        if (isPublic && dateKey == todayKey) {
          todayPublicClips += 1;
        }
        if (latestRecordedDateKey == null ||
            dateKey.compareTo(latestRecordedDateKey) > 0) {
          latestRecordedDateKey = dateKey;
        }
      }
    }

    final Set<String> allActiveDays = <String>{
      ...sessionMinutesByDay.keys,
      ...recordingCountByDay.keys,
    };

    String? latestPracticedDateKey;
    for (final String dayKey in allActiveDays) {
      if (latestPracticedDateKey == null ||
          dayKey.compareTo(latestPracticedDateKey) > 0) {
        latestPracticedDateKey = dayKey;
      }
    }

    final int todayPracticeSessions = sessionCountByDay[todayKey] ?? 0;
    final int todayRecordings = recordingCountByDay[todayKey] ?? 0;
    final int todayMinutes =
        (sessionMinutesByDay[todayKey] ?? 0) +
        (recordingMinutesByDay[todayKey] ?? 0);
    final bool dailyGoalMet = todayMinutes >= goal.dailyTargetMinutes;

    final List<GuitarPracticeDayBucket> last7Days = <GuitarPracticeDayBucket>[];
    int weeklyPracticedDays = 0;
    for (int offset = 6; offset >= 0; offset--) {
      final DateTime day = todayJstDate.subtract(Duration(days: offset));
      final String key = _formatYmd(day);
      final int dayMinutes =
          (sessionMinutesByDay[key] ?? 0) + (recordingMinutesByDay[key] ?? 0);
      final int daySessions = sessionCountByDay[key] ?? 0;
      final int dayRecs = recordingCountByDay[key] ?? 0;
      final bool practiced = dayMinutes > 0 || daySessions > 0 || dayRecs > 0;
      if (practiced) {
        weeklyPracticedDays += 1;
      }
      last7Days.add(
        GuitarPracticeDayBucket(
          dateKey: key,
          totalMinutes: dayMinutes,
          sessionCount: daySessions,
          recordingCount: dayRecs,
          goalMet: dayMinutes >= goal.dailyTargetMinutes,
        ),
      );
    }

    final int streakDays = _calculateJstStreak(allActiveDays, todayJstDate);
    final GuitarPracticeMonitorStatus status;
    final String nextActionText;
    if (dailyGoalMet) {
      status = GuitarPracticeMonitorStatus.goalMet;
      nextActionText = todayRecordings == 0
          ? '本日の目標分数達成済みです。余裕があれば 1 テイク録音を残しましょう。'
          : '本日の目標達成＆録音完了！連続記録を明日へつなぎましょう。';
    } else if (todayMinutes > 0 ||
        todayPracticeSessions > 0 ||
        todayRecordings > 0) {
      status = GuitarPracticeMonitorStatus.inProgress;
      final int remaining = (goal.dailyTargetMinutes - todayMinutes).clamp(
        1,
        360,
      );
      nextActionText = '目標まであと $remaining 分です。タイマーで記録して日次目標を達成しましょう。';
    } else {
      status = GuitarPracticeMonitorStatus.notStartedToday;
      nextActionText = goal.currentSongTitle.isNotEmpty
          ? 'まず 5 分だけでも「${goal.currentSongTitle}」を弾いて今日の練習を開始しましょう。'
          : 'まず 5 分だけでもメトロノーム練習を始めて今日の練習を記録しましょう。';
    }

    return GuitarPracticeMonitorSummary(
      todayDateKey: todayKey,
      todayMinutes: todayMinutes,
      dailyTargetMinutes: goal.dailyTargetMinutes,
      dailyGoalMet: dailyGoalMet,
      todayPracticeSessions: todayPracticeSessions,
      todayRecordings: todayRecordings,
      todayPublicClips: todayPublicClips,
      weeklyPracticedDays: weeklyPracticedDays,
      weeklyTargetDays: goal.weeklyTargetDays,
      streakDays: streakDays,
      totalPracticeMinutes: totalSessionMinutes + totalRecordingMinutes,
      totalPracticeSessions: sessions.length,
      totalRecordings: recordings.length,
      publicRecordings: publicRecordings,
      totalPlays: totalPlays,
      totalLikes: totalLikes,
      latestPracticedDateKey: latestPracticedDateKey,
      latestRecordedDateKey: latestRecordedDateKey,
      status: status,
      nextActionText: nextActionText,
      last7Days: List<GuitarPracticeDayBucket>.unmodifiable(last7Days),
    );
  }

  static int _calculateJstStreak(
    final Set<String> activeDays,
    final DateTime todayJstDate,
  ) {
    if (activeDays.isEmpty) return 0;
    final String todayKey = _formatYmd(todayJstDate);
    final DateTime yesterdayDate = todayJstDate.subtract(
      const Duration(days: 1),
    );
    final String yesterdayKey = _formatYmd(yesterdayDate);

    DateTime cursor;
    if (activeDays.contains(todayKey)) {
      cursor = todayJstDate;
    } else if (activeDays.contains(yesterdayKey)) {
      cursor = yesterdayDate;
    } else {
      return 0;
    }

    int streak = 0;
    while (activeDays.contains(_formatYmd(cursor))) {
      streak += 1;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  static DateTime _jstCalendarDate(final DateTime utcNow) {
    final DateTime jst = utcNow.add(_jstOffset);
    return DateTime.utc(jst.year, jst.month, jst.day);
  }

  static String _formatYmd(final DateTime dt) {
    final String y = dt.year.toString().padLeft(4, '0');
    final String m = dt.month.toString().padLeft(2, '0');
    final String d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

int? _parseInt(final dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

DateTime? _parseDateTime(final dynamic raw) {
  if (raw == null) return null;
  final String text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}

String _normalizeDateKey(final String raw, {final DateTime? fallback}) {
  if (raw.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(raw)) {
    return raw.substring(0, 10);
  }
  if (fallback != null) {
    return GuitarPracticeMonitorService.toJstDateKey(fallback);
  }
  return '';
}

String? _normalizeNullableString(final dynamic raw) {
  if (raw == null) return null;
  final String text = raw.toString().trim();
  return text.isEmpty ? null : text;
}

List<String> _parseStringList(final dynamic raw) {
  if (raw is! List) return const <String>[];
  return raw
      .map((final dynamic item) => item?.toString().trim() ?? '')
      .where((final String item) => item.isNotEmpty)
      .toList(growable: false);
}
