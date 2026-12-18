/// 日替わり数字当てゲーム（1日1問・4桁・6回まで）の純粋ロジック。
///
/// 日付をシードにその日の答えを決めるため、端末や再起動によらず
/// 同じ日は必ず同じ答えになる。Flutter に依存しないので VM テストで
/// そのまま検証できる。
enum DigitHint {
  /// 数字も位置も一致。
  exact,

  /// 数字は答えに含まれるが位置が違う。
  present,

  /// 数字は答えに含まれない。
  absent,
}

/// 1日分のゲーム状態（不変）。予想の追加は新しいインスタンスを返す。
class DailyNumberGame {
  DailyNumberGame._({
    required this.dateKey,
    required this.answer,
    required List<List<int>> guesses,
  }) : guesses = List<List<int>>.unmodifiable(
          guesses.map((guess) => List<int>.unmodifiable(guess)),
        );

  /// [date] の年月日の新規ゲームを作る。
  factory DailyNumberGame.forDate(DateTime date) {
    return DailyNumberGame._(
      dateKey: dateKeyFor(date),
      answer: answerForDate(date),
      guesses: const <List<int>>[],
    );
  }

  /// テスト用: 答えを直接指定してゲームを作る。
  factory DailyNumberGame.withAnswer({
    required DateTime date,
    required List<int> answer,
    List<List<int>> guesses = const <List<int>>[],
  }) {
    if (!isValidAnswer(answer)) {
      throw ArgumentError.value(
        answer,
        'answer',
        '答えは重複のない4桁（先頭は0以外）で指定してください',
      );
    }
    return DailyNumberGame._(
      dateKey: dateKeyFor(date),
      answer: List<int>.unmodifiable(answer),
      guesses: guesses,
    );
  }

  /// 保存済み JSON から復元する。保存日が [date] と異なる場合や
  /// 内容が壊れている場合は、日次リセットとして新規ゲームを返す。
  factory DailyNumberGame.restore(DateTime date, Map<String, dynamic>? json) {
    final fresh = DailyNumberGame.forDate(date);
    if (json == null || json['dateKey'] != fresh.dateKey) return fresh;
    final rawGuesses = json['guesses'];
    if (rawGuesses is! List) return fresh;
    final guesses = <List<int>>[];
    for (final raw in rawGuesses) {
      if (raw is! List) return fresh;
      final guess = raw.map((value) => value is int ? value : -1).toList();
      if (!isValidGuess(guess)) return fresh;
      guesses.add(guess);
    }
    if (guesses.length > maxGuesses) return fresh;
    return DailyNumberGame._(
      dateKey: fresh.dateKey,
      answer: fresh.answer,
      guesses: guesses,
    );
  }

  /// 答え・予想の桁数。
  static const int digitCount = 4;

  /// 1日に予想できる上限回数。
  static const int maxGuesses = 6;

  /// 対象日を表すキー（例: 2026-12-18）。
  final String dateKey;

  /// その日の答え（重複なし4桁、先頭は0以外）。
  final List<int> answer;

  /// これまでの予想（最大 [maxGuesses] 件）。
  final List<List<int>> guesses;

  /// 最後の予想が答えと完全一致したか。
  bool get isWon => guesses.isNotEmpty && _listEquals(guesses.last, answer);

  /// 正解したか、回数上限に達して終了したか。
  bool get isFinished => isWon || guesses.length >= maxGuesses;

  /// あと何回予想できるか。
  int get remainingGuesses => maxGuesses - guesses.length;

  /// [date] の年月日から 'yyyy-MM-dd' 形式のキーを作る。
  static String dateKeyFor(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  /// 日付をシードに、その日の答えを決定的に生成する。
  static List<int> answerForDate(DateTime date) {
    var state = _seedFromDateKey(dateKeyFor(date));
    int nextRandom() {
      // xorshift32: 32bit 演算のみで完結させ、Web でも決定的に動かす。
      state ^= (state << 13) & 0xFFFFFFFF;
      state ^= state >> 17;
      state ^= (state << 5) & 0xFFFFFFFF;
      state &= 0xFFFFFFFF;
      return state;
    }

    final digits = List<int>.generate(10, (index) => index);
    // Fisher-Yates シャッフルで先頭4桁を取り出す。
    for (var i = digits.length - 1; i > 0; i--) {
      final j = nextRandom() % (i + 1);
      final tmp = digits[i];
      digits[i] = digits[j];
      digits[j] = tmp;
    }
    final answer = digits.sublist(0, digitCount);
    if (answer.first == 0) {
      // 先頭が0の場合は後ろの非0と入れ替えて4桁の数にする。
      final swapIndex = answer.indexWhere((digit) => digit != 0, 1);
      final tmp = answer[0];
      answer[0] = answer[swapIndex];
      answer[swapIndex] = tmp;
    }
    return List<int>.unmodifiable(answer);
  }

  static int _seedFromDateKey(String dateKey) {
    var hash = 0;
    for (final unit in dateKey.codeUnits) {
      hash = (hash * 31 + unit) & 0xFFFFFFFF;
    }
    // xorshift はシード0で常に0になるため、0 の場合は固定値に置き換える。
    return hash == 0 ? 0x9E3779B9 : hash;
  }

  /// 予想として妥当か（4桁・重複なし・各桁0〜9）。
  static bool isValidGuess(List<int> guess) {
    if (guess.length != digitCount) return false;
    if (guess.any((digit) => digit < 0 || digit > 9)) return false;
    return guess.toSet().length == digitCount;
  }

  /// 答えとして妥当か（予想の条件に加え、先頭が0でない）。
  static bool isValidAnswer(List<int> answer) {
    return isValidGuess(answer) && answer.first != 0;
  }

  /// [guess] の桁ごとのヒントを返す。
  List<DigitHint> evaluate(List<int> guess) {
    if (!isValidGuess(guess)) {
      throw ArgumentError.value(guess, 'guess', '予想は重複のない4桁で指定してください');
    }
    return List<DigitHint>.generate(digitCount, (index) {
      if (guess[index] == answer[index]) return DigitHint.exact;
      if (answer.contains(guess[index])) return DigitHint.present;
      return DigitHint.absent;
    });
  }

  /// 予想を1件追加した新しいゲームを返す。
  DailyNumberGame addGuess(List<int> guess) {
    if (isFinished) {
      throw StateError('このゲームは既に終了しています');
    }
    if (!isValidGuess(guess)) {
      throw ArgumentError.value(guess, 'guess', '予想は重複のない4桁で指定してください');
    }
    return DailyNumberGame._(
      dateKey: dateKey,
      answer: answer,
      guesses: <List<int>>[...guesses, guess],
    );
  }

  /// 端末保存用の JSON。答えは日付から再生成できるため保存しない。
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'dateKey': dateKey,
      'guesses': guesses.map((guess) => guess.toList()).toList(),
    };
  }

  static bool _listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
