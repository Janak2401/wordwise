import 'dart:convert';
import '../../core/constants/game_constants.dart';
import '../models/guess_result.dart';

/// A backup problem with a message that can be shown to the player.
class BackupException implements Exception {
  final String message;
  const BackupException(this.message);

  @override
  String toString() => message;
}

/// Everything a backup file holds. Words are stored as text, because database ids can differ
/// between installs.
class BackupData {
  static const String app = 'wordwise';

  /// Bump when the layout changes in a way older app versions cannot read.
  static const int formatVersion = 1;

  final DateTime createdAt;
  final String appVersion;
  final Map<String, dynamic> settings;
  final Map<String, dynamic> stats;

  /// `{word, savedAt, notes}`
  final List<Map<String, dynamic>> bookmarks;

  /// `{word, date, solved, guesses}`, one per day
  final List<Map<String, dynamic>> history;

  /// Saved games by date key, with the target as `word`
  final Map<String, Map<String, dynamic>> savedGames;

  const BackupData({
    required this.createdAt,
    required this.appVersion,
    required this.settings,
    required this.stats,
    required this.bookmarks,
    required this.history,
    required this.savedGames,
  });

  int get gamesPlayed => stats['totalPlayed'] as int;

  /// Every word the backup refers to.
  Set<String> get words => {
        for (final b in bookmarks) b['word'] as String,
        for (final h in history) h['word'] as String,
        for (final g in savedGames.values) g['word'] as String,
      };

  String encode() => const JsonEncoder.withIndent(' ').convert({
        'app': app,
        'formatVersion': formatVersion,
        'createdAt': createdAt.toIso8601String(),
        'appVersion': appVersion,
        'settings': settings,
        'stats': stats,
        'bookmarks': bookmarks,
        'history': history,
        'savedGames': savedGames,
      });

  /// Reads a backup file and checks every value, so a damaged file is refused before anything
  /// in the app changes.
  static BackupData parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw const BackupException('This is not a WordWise backup file.');
    }
    if (root is! Map<String, dynamic> || root['app'] != app) {
      throw const BackupException('This is not a WordWise backup file.');
    }
    final version = root['formatVersion'];
    if (version is int && version > formatVersion) {
      throw const BackupException('This backup was made by a newer version of WordWise. Update the app first.');
    }
    try {
      _check(version == 1);
      return BackupData(
        createdAt: DateTime.parse(root['createdAt'] as String),
        appVersion: root['appVersion'] as String,
        settings: _settings(root['settings'] as Map<String, dynamic>),
        stats: _stats(root['stats'] as Map<String, dynamic>),
        bookmarks: _bookmarks(root['bookmarks'] as List),
        history: _history(root['history'] as List),
        savedGames: _savedGames(root['savedGames'] as Map<String, dynamic>),
      );
    } on FormatException {
      throw const BackupException('This backup file is damaged.');
    } on TypeError {
      throw const BackupException('This backup file is damaged.');
    }
  }

  static void _check(bool ok) {
    if (!ok) throw const FormatException();
  }

  static int _count(Object? value) {
    _check(value is int && value >= 0);
    return value as int;
  }

  static String _word(Object? value) {
    final word = value as String;
    _check(RegExp(r'^[A-Z]+$').hasMatch(word) && GameConstants.supportedLengths.contains(word.length));
    return word;
  }

  static String _dateKey(Object? value) {
    final key = value as String;
    // Comparing with the formatted date also rejects dates such as 2026-02-31.
    _check(GameConstants.dateKey(DateTime.parse(key)) == key);
    return key;
  }

  static Map<String, dynamic> _settings(Map<String, dynamic> raw) {
    final length = raw['preferredWordLength'] as int;
    _check(GameConstants.supportedLengths.contains(length));
    return {
      'hapticEnabled': raw['hapticEnabled'] as bool,
      'isDarkMode': raw['isDarkMode'] as bool,
      'preferredWordLength': length,
    };
  }

  static Map<String, dynamic> _stats(Map<String, dynamic> raw) {
    final played = _count(raw['totalPlayed']);
    final won = _count(raw['totalWon']);
    final streak = _count(raw['currentStreak']);
    final maxStreak = _count(raw['maxStreak']);
    final last = raw['lastPlayedDate'] == null ? null : _dateKey(raw['lastPlayedDate']);
    final distribution = [for (final n in raw['guessDistribution'] as List) _count(n)];
    _check(won <= played && streak <= maxStreak);
    _check(distribution.length == GameConstants.maxGuessesOverall);
    return {
      'totalPlayed': played,
      'totalWon': won,
      'currentStreak': streak,
      'maxStreak': maxStreak,
      'lastPlayedDate': last,
      'guessDistribution': distribution,
    };
  }

  static List<Map<String, dynamic>> _bookmarks(List<dynamic> raw) {
    final bookmarks = [
      for (final b in raw.cast<Map<String, dynamic>>())
        {
          'word': _word(b['word']),
          'savedAt': DateTime.parse(b['savedAt'] as String).toIso8601String(),
          'notes': b['notes'] as String?,
        },
    ];
    _check(bookmarks.map((b) => b['word']).toSet().length == bookmarks.length);
    return bookmarks;
  }

  static List<Map<String, dynamic>> _history(List<dynamic> raw) {
    final history = [
      for (final h in raw.cast<Map<String, dynamic>>())
        {
          'word': _word(h['word']),
          'date': _dateKey(h['date']),
          'solved': h['solved'] as bool,
          'guesses': h['guesses'] == null ? null : _count(h['guesses']),
        },
    ];
    _check(history.map((h) => h['date']).toSet().length == history.length);
    return history;
  }

  static Map<String, Map<String, dynamic>> _savedGames(Map<String, dynamic> raw) {
    return raw.map((date, value) {
      final game = value as Map<String, dynamic>;
      final word = _word(game['word']);
      final rows = [
        for (final row in game['submittedRows'] as List)
          [
            for (final cell in (row as List).cast<Map<String, dynamic>>())
              {'char': _letter(cell['char']), 'evaluation': _evaluation(cell['evaluation'])},
          ],
      ];
      _check(rows.isNotEmpty && rows.length <= GameConstants.getMaxGuesses(word.length));
      _check(rows.every((row) => row.length == word.length));
      final status = game['status'] as String;
      _check(const {'playing', 'won', 'lost'}.contains(status));
      return MapEntry(_dateKey(date), {
        'word': word,
        'submittedRows': rows,
        'keyEvaluations': (game['keyEvaluations'] as Map<String, dynamic>)
            .map((key, eval) => MapEntry(_letter(key), _evaluation(eval))),
        'status': status,
      });
    });
  }

  static String _letter(Object? value) {
    final letter = value as String;
    _check(RegExp(r'^[A-Z]$').hasMatch(letter));
    return letter;
  }

  static String _evaluation(Object? value) {
    final name = value as String;
    _check(LetterEvaluation.values.any((e) => e.name == name));
    return name;
  }
}
