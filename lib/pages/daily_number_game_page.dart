import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/daily_number_game.dart';

/// 日替わり数字当て: 1日1問、重複のない4桁の数字を6回以内に当てるゲーム。
///
/// 答えは日付から決定的に決まり、進行状況は端末内
/// (SharedPreferences) にだけ保存する。日付が変われば自動で
/// 新しい問題になる。
class DailyNumberGamePage extends StatefulWidget {
  const DailyNumberGamePage({super.key});

  @override
  State<DailyNumberGamePage> createState() => _DailyNumberGamePageState();
}

class _DailyNumberGamePageState extends State<DailyNumberGamePage> {
  static const String _storageKey = 'daily_number_game_v1';

  final List<TextEditingController> _controllers =
      List<TextEditingController>.generate(
    DailyNumberGame.digitCount,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List<FocusNode>.generate(
    DailyNumberGame.digitCount,
    (_) => FocusNode(),
  );

  DailyNumberGame? _game;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic>? json;
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          json = decoded;
        }
      } on FormatException {
        json = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _game = DailyNumberGame.restore(DateTime.now(), json);
    });
  }

  Future<void> _save() async {
    final game = _game;
    if (game == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(game.toJson()));
  }

  void _onDigitChanged(int index, String value) {
    if (_errorText != null) {
      setState(() {
        _errorText = null;
      });
    }
    if (value.isNotEmpty && index < DailyNumberGame.digitCount - 1) {
      _focusNodes[index + 1].requestFocus();
    }
    if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  void _submitGuess() {
    final game = _game;
    if (game == null || game.isFinished) return;
    final digits = <int>[];
    for (final controller in _controllers) {
      final text = controller.text.trim();
      final digit = text.length == 1 ? int.tryParse(text) : null;
      if (digit == null) {
        setState(() {
          _errorText = '4つの欄すべてに数字を入力してください';
        });
        return;
      }
      digits.add(digit);
    }
    if (!DailyNumberGame.isValidGuess(digits)) {
      setState(() {
        _errorText = '同じ数字は使えません。重複のない4桁にしてください';
      });
      return;
    }
    setState(() {
      _game = game.addGuess(digits);
      _errorText = null;
      for (final controller in _controllers) {
        controller.clear();
      }
    });
    _focusNodes.first.requestFocus();
    unawaited(_save());
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    return Scaffold(
      appBar: AppBar(title: const Text('日替わり数字当て')),
      body: SafeArea(
        child: game == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${game.dateKey} の問題',
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '残り${game.remainingGuesses}回',
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    const _RulesCard(),
                    const SizedBox(height: 24),
                    if (game.guesses.isNotEmpty) ...[
                      _GuessHistory(game: game),
                      const SizedBox(height: 24),
                    ],
                    if (game.isFinished)
                      _ResultPanel(game: game)
                    else
                      _buildInputSection(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildInputSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < DailyNumberGame.digitCount; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              SizedBox(
                width: 56,
                child: TextField(
                  key: Key('daily_number_digit_input_$i'),
                  controller: _controllers[i],
                  focusNode: _focusNodes[i],
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(1),
                  ],
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                  onChanged: (value) => _onDigitChanged(i, value),
                ),
              ),
            ],
          ],
        ),
        if (_errorText != null) ...[
          const SizedBox(height: 12),
          Text(
            _errorText!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 16),
        ElevatedButton(
          key: const Key('daily_number_submit'),
          onPressed: _submitGuess,
          child: const Text('予想する'),
        ),
      ],
    );
  }
}

/// 遊び方とヒント色の凡例。
class _RulesCard extends StatelessWidget {
  const _RulesCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('遊び方', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text('・ 答えは重複のない4桁の数字です（先頭は0ではありません）'),
            Text('・ 予想は6回まで。日付が変わると新しい問題になります'),
            SizedBox(height: 8),
            _LegendRow(color: Colors.green, label: '数字も位置も一致'),
            SizedBox(height: 4),
            _LegendRow(color: Colors.orange, label: '数字は含まれるが位置が違う'),
            SizedBox(height: 4),
            _LegendRow(color: Colors.grey, label: 'その数字は含まれない'),
          ],
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 8),
        Text(label),
      ],
    );
  }
}

/// これまでの予想と桁ごとのヒント。
class _GuessHistory extends StatelessWidget {
  const _GuessHistory({super.key, required this.game});

  final DailyNumberGame game;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < game.guesses.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _buildGuessRow(i),
        ],
      ],
    );
  }

  Widget _buildGuessRow(int index) {
    final guess = game.guesses[index];
    final hints = game.evaluate(guess);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(width: 56, child: Text('${index + 1}回目')),
        for (var j = 0; j < DailyNumberGame.digitCount; j++) ...[
          if (j > 0) const SizedBox(width: 6),
          _DigitTile(digit: guess[j], hint: hints[j]),
        ],
      ],
    );
  }
}

class _DigitTile extends StatelessWidget {
  const _DigitTile({super.key, required this.digit, required this.hint});

  final int digit;
  final DigitHint hint;

  Color get _color {
    switch (hint) {
      case DigitHint.exact:
        return Colors.green;
      case DigitHint.present:
        return Colors.orange;
      case DigitHint.absent:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 52,
      decoration: BoxDecoration(
        color: _color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        child: Text(
          '$digit',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

/// 終了時の結果表示。正解・回数切れのどちらでも答えを開示する。
class _ResultPanel extends StatelessWidget {
  const _ResultPanel({super.key, required this.game});

  final DailyNumberGame game;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('daily_number_result'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              game.isWon ? '正解です！' : '残念、今日はここまでです',
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              game.isWon
                  ? '${game.guesses.length}回目で当たりました。答えは ${game.answer.join('')} でした'
                  : '答えは ${game.answer.join('')} でした',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            const Text('明日も挑戦してください', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
