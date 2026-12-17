import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/daily_number_game.dart';

void main() {
  group('answerForDate', () {
    test('同じ日付では時刻によらず同じ答えになる', () {
      final morning = DailyNumberGame.answerForDate(DateTime(2026, 12, 18, 8));
      final night = DailyNumberGame.answerForDate(DateTime(2026, 12, 18, 23));
      expect(night, morning);
    });

    test('1年分のすべての日で重複のない4桁（先頭は0以外）になる', () {
      var day = DateTime(2026, 1, 1);
      for (var i = 0; i < 365; i++) {
        final answer = DailyNumberGame.answerForDate(day);
        expect(
          DailyNumberGame.isValidAnswer(answer),
          isTrue,
          reason: '$day -> $answer',
        );
        day = day.add(const Duration(days: 1));
      }
    });

    test('日付が変われば答えも変わり得る', () {
      final answers = <String>{};
      var day = DateTime(2026, 12, 1);
      for (var i = 0; i < 30; i++) {
        answers.add(DailyNumberGame.answerForDate(day).join());
        day = day.add(const Duration(days: 1));
      }
      expect(answers.length, greaterThan(10));
    });
  });

  group('dateKeyFor', () {
    test('yyyy-MM-dd 形式で0埋めする', () {
      expect(DailyNumberGame.dateKeyFor(DateTime(2026, 1, 5)), '2026-01-05');
      expect(DailyNumberGame.dateKeyFor(DateTime(2026, 12, 18)), '2026-12-18');
    });
  });

  group('isValidGuess', () {
    test('重複のない4桁は妥当', () {
      expect(DailyNumberGame.isValidGuess(const [0, 1, 2, 3]), isTrue);
      expect(DailyNumberGame.isValidGuess(const [9, 8, 7, 6]), isTrue);
    });

    test('重複・桁数不足・範囲外は不正', () {
      expect(DailyNumberGame.isValidGuess(const [1, 1, 2, 3]), isFalse);
      expect(DailyNumberGame.isValidGuess(const [1, 2, 3]), isFalse);
      expect(DailyNumberGame.isValidGuess(const [1, 2, 3, 4, 5]), isFalse);
      expect(DailyNumberGame.isValidGuess(const [1, 2, 3, 10]), isFalse);
      expect(DailyNumberGame.isValidGuess(const [1, 2, 3, -1]), isFalse);
    });
  });

  group('evaluate', () {
    final game = DailyNumberGame.withAnswer(
      date: DateTime(2026, 12, 18),
      answer: const [1, 2, 3, 4],
    );

    test('完全一致はすべて exact', () {
      expect(
        game.evaluate(const [1, 2, 3, 4]),
        List<DigitHint>.filled(4, DigitHint.exact),
      );
    });

    test('全数字が位置だけ違う場合はすべて present', () {
      expect(
        game.evaluate(const [4, 3, 2, 1]),
        List<DigitHint>.filled(4, DigitHint.present),
      );
    });

    test('含まれない数字は absent', () {
      expect(
        game.evaluate(const [5, 6, 7, 8]),
        List<DigitHint>.filled(4, DigitHint.absent),
      );
    });

    test('桁ごとに混在するヒントを返す', () {
      expect(game.evaluate(const [1, 5, 2, 8]), const [
        DigitHint.exact,
        DigitHint.absent,
        DigitHint.present,
        DigitHint.absent,
      ]);
    });

    test('不正な予想は ArgumentError', () {
      expect(() => game.evaluate(const [1, 1, 2, 3]), throwsArgumentError);
    });
  });

  group('addGuess とゲーム進行', () {
    test('新規ゲームは残り6回で未終了', () {
      final game = DailyNumberGame.forDate(DateTime(2026, 12, 18));
      expect(game.remainingGuesses, DailyNumberGame.maxGuesses);
      expect(game.isFinished, isFalse);
      expect(game.isWon, isFalse);
    });

    test('間違った予想で残り回数が減る', () {
      final game = DailyNumberGame.withAnswer(
        date: DateTime(2026, 12, 18),
        answer: const [1, 2, 3, 4],
      );
      final next = game.addGuess(const [5, 6, 7, 8]);
      expect(next.guesses.length, 1);
      expect(next.remainingGuesses, 5);
      expect(next.isFinished, isFalse);
      // 元のゲームは不変のまま。
      expect(game.guesses, isEmpty);
    });

    test('正解で勝利終了する', () {
      final game = DailyNumberGame.withAnswer(
        date: DateTime(2026, 12, 18),
        answer: const [1, 2, 3, 4],
      );
      final won = game.addGuess(const [1, 2, 3, 4]);
      expect(won.isWon, isTrue);
      expect(won.isFinished, isTrue);
    });

    test('6回外すと終了し、それ以上は予想できない', () {
      var game = DailyNumberGame.withAnswer(
        date: DateTime(2026, 12, 18),
        answer: const [1, 2, 3, 4],
      );
      const wrongGuesses = <List<int>>[
        [5, 6, 7, 8],
        [5, 6, 7, 9],
        [5, 6, 8, 9],
        [5, 7, 8, 9],
        [6, 7, 8, 9],
        [0, 5, 6, 7],
      ];
      for (final guess in wrongGuesses) {
        game = game.addGuess(guess);
      }
      expect(game.isFinished, isTrue);
      expect(game.isWon, isFalse);
      expect(game.remainingGuesses, 0);
      expect(() => game.addGuess(const [0, 1, 2, 3]), throwsStateError);
    });

    test('不正な予想は ArgumentError', () {
      final game = DailyNumberGame.forDate(DateTime(2026, 12, 18));
      expect(() => game.addGuess(const [1, 1, 2, 3]), throwsArgumentError);
    });
  });

  group('toJson / restore', () {
    test('同じ日付なら予想履歴を復元できる', () {
      final date = DateTime(2026, 12, 18);
      final game = DailyNumberGame.forDate(
        date,
      ).addGuess(const [0, 1, 2, 3]).addGuess(const [4, 5, 6, 7]);
      final restored = DailyNumberGame.restore(date, game.toJson());
      expect(restored.dateKey, game.dateKey);
      expect(restored.answer, game.answer);
      expect(restored.guesses, game.guesses);
      expect(restored.remainingGuesses, 4);
    });

    test('日付が変われば日次リセットされる', () {
      final game = DailyNumberGame.forDate(
        DateTime(2026, 12, 18),
      ).addGuess(const [0, 1, 2, 3]);
      final restored = DailyNumberGame.restore(
        DateTime(2026, 12, 19),
        game.toJson(),
      );
      expect(restored.dateKey, '2026-12-19');
      expect(restored.guesses, isEmpty);
      expect(restored.remainingGuesses, DailyNumberGame.maxGuesses);
    });

    test('保存データが無い・壊れている場合は新規ゲームになる', () {
      final date = DateTime(2026, 12, 18);
      expect(DailyNumberGame.restore(date, null).guesses, isEmpty);
      expect(
        DailyNumberGame.restore(date, <String, dynamic>{
          'dateKey': '2026-12-18',
          'guesses': 'not-a-list',
        }).guesses,
        isEmpty,
      );
      expect(
        DailyNumberGame.restore(date, <String, dynamic>{
          'dateKey': '2026-12-18',
          'guesses': <List<int>>[
            [1, 1, 2, 3],
          ],
        }).guesses,
        isEmpty,
      );
    });
  });
}
