import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:wordwise/data/models/word.dart';
import 'package:wordwise/data/repositories/dictionary_repository.dart';
import 'package:wordwise/features/game/providers/game_provider.dart';
import 'package:wordwise/features/stats/providers/stats_provider.dart';

/// In-memory stand-in for the SQLite-backed repository.
class _FakeRepo extends DictionaryRepository {
  static const _words = {
    5: Word(id: 1, word: 'CRANE', length: 5, definition: 'A tall wading bird'),
    6: Word(id: 2, word: 'PLANET', length: 6, definition: 'A body orbiting a star'),
  };
  final Set<String> valid = {'SLATE', 'CRANE', 'STORM', 'PLANET', 'STREAM'};
  final List<({bool solved, int guesses})> results = [];

  /// When set, validation waits for it, so a test can submit twice while the first is pending.
  Completer<void>? validationGate;

  @override
  Future<Word?> getDailyWord(DateTime date, int length) async => _words[length];

  @override
  Future<bool> isValidWord(String word) async {
    await validationGate?.future;
    return valid.contains(word.toUpperCase());
  }

  @override
  Future<bool> isBookmarked(int wordId) async => false;

  @override
  Future<void> recordDailyResult({
    required DateTime date,
    required int wordId,
    required int wordLength,
    required bool solved,
    required int guesses,
  }) async {
    results.add((solved: solved, guesses: guesses));
  }
}

class _CountingStats extends StatsNotifier {
  int recorded = 0;

  @override
  Future<void> recordGameResult({required bool won, required int guessesUsed, required DateTime date}) async {
    recorded++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeRepo repo;
  late _CountingStats stats;
  late GameNotifier game;

  setUp(() async {
    // Haptics are platform calls; answer them so they don't error in tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    repo = _FakeRepo();
    stats = _CountingStats();
    game = GameNotifier(repo, FlutterTts(), stats);
    await pumpEventQueue();
  });

  Future<void> type(String word) async {
    for (final letter in word.split('')) {
      game.addLetter(letter);
    }
    await game.submitGuess();
  }

  test('starts on the 5-letter word', () {
    expect(game.state.targetWord?.word, 'CRANE');
    expect(game.state.maxGuesses, 6);
    expect(game.state.isLengthLocked, isFalse);
  });

  test('typing stops at the word length', () {
    for (final letter in 'SLATES'.split('')) {
      game.addLetter(letter);
    }
    expect(game.state.currentInput, 'SLATE');
  });

  test('a short guess is rejected', () async {
    await type('SLA');
    expect(game.state.message, 'Not enough letters');
    expect(game.state.submittedRows, isEmpty);
  });

  test('an unknown word is rejected and kept for editing', () async {
    await type('ZZZZZ');
    expect(game.state.message, 'Not in word list');
    expect(game.state.submittedRows, isEmpty);
    expect(game.state.currentInput, 'ZZZZZ');
  });

  test('the length can change before the first guess', () async {
    await game.changeLength(6);
    expect(game.state.targetWord?.word, 'PLANET');
    expect(game.state.maxGuesses, 7);
  });

  test('the length locks after the first guess', () async {
    await type('SLATE');
    expect(game.state.submittedRows, hasLength(1));
    expect(game.state.isLengthLocked, isTrue);

    await game.changeLength(6);
    expect(game.state.targetWord?.word, 'CRANE');
    expect(game.state.submittedRows, hasLength(1));
  });

  test('a win records exactly one result', () async {
    await type('SLATE');
    await type('CRANE');
    expect(game.state.status, GameStatus.won);
    expect(repo.results, [(solved: true, guesses: 2)]);
    expect(stats.recorded, 1);

    // Input is ignored once the game is over.
    await type('STORM');
    expect(game.state.submittedRows, hasLength(2));
    expect(repo.results, hasLength(1));
  });

  test('using every guess without solving is a loss', () async {
    for (var i = 0; i < 6; i++) {
      await type('STORM');
    }
    expect(game.state.status, GameStatus.lost);
    expect(repo.results, [(solved: false, guesses: 6)]);
    expect(stats.recorded, 1);
  });

  test('pressing ENTER twice while validating adds only one row', () async {
    'SLATE'.split('').forEach(game.addLetter);
    repo.validationGate = Completer<void>();

    final first = game.submitGuess();
    final second = game.submitGuess();
    repo.validationGate!.complete();
    await Future.wait([first, second]);

    expect(game.state.submittedRows, hasLength(1));
  });
}
