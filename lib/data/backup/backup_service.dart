import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import '../datasources/game_state_store.dart';
import '../datasources/settings_store.dart';
import '../datasources/stats_store.dart';
import 'backup_data.dart';

/// Collects the player's data for a backup and puts a backup back.
///
/// The data lives in SQLite and Hive, which cannot share a transaction. So a restore first writes
/// a safety copy of the current data to [folder]; while that file exists the restore is unfinished,
/// and [recoverInterrupted] undoes it on the next launch.
class BackupService {
  static const String _safetyName = 'restore_safety_copy.json';

  final Database db;
  final Directory folder;

  const BackupService(this.db, this.folder);

  File get _safetyFile => File('${folder.path}/$_safetyName');

  /// The current data. It has already been through [BackupData.parse], so what gets written to a
  /// file is known to be readable again.
  Future<BackupData> capture({required String appVersion}) async {
    final bookmarks = await db.rawQuery(
      'SELECT w.word, b.saved_at, b.notes FROM word_bank b JOIN words w ON w.id = b.word_id ORDER BY b.saved_at',
    );
    final history = await db.rawQuery(
      'SELECT w.word, h.played_date, h.solved, h.guesses FROM daily_history h '
      'JOIN words w ON w.id = h.word_id ORDER BY h.played_date',
    );
    final wordById = {
      for (final row in await db.query('words', columns: ['id', 'word'])) row['id']: row['word'] as String,
    };

    final savedGames = <String, Map<String, dynamic>>{};
    for (final key in GameStateStore.box.keys) {
      final game = GameStateStore.getSavedGame(key as String)!;
      final word = wordById[game['targetWordId']];
      // Without its word a game cannot be shown any more, in the app or from a backup.
      if (word == null) continue;
      savedGames[key] = {
        'word': word,
        'submittedRows': game['submittedRows'],
        'keyEvaluations': game['keyEvaluations'],
        'status': game['status'],
      };
    }

    final data = BackupData(
      createdAt: DateTime.now(),
      appVersion: appVersion,
      settings: {
        'hapticEnabled': SettingsStore.hapticEnabled,
        'isDarkMode': SettingsStore.isDarkMode,
        'preferredWordLength': SettingsStore.preferredWordLength,
      },
      stats: {
        'totalPlayed': StatsStore.totalPlayed,
        'totalWon': StatsStore.totalWon,
        'currentStreak': StatsStore.storedStreak,
        'maxStreak': StatsStore.maxStreak,
        'lastPlayedDate': StatsStore.lastPlayedDate,
        'guessDistribution': StatsStore.guessDistribution,
      },
      bookmarks: [
        for (final b in bookmarks) {'word': b['word'], 'savedAt': b['saved_at'], 'notes': b['notes']},
      ],
      history: [
        for (final h in history)
          {'word': h['word'], 'date': h['played_date'], 'solved': h['solved'] == 1, 'guesses': h['guesses']},
      ],
      savedGames: savedGames,
    );
    return BackupData.parse(data.encode());
  }

  /// Parses and checks a backup file without changing anything.
  Future<BackupData> read(List<int> bytes) async {
    final data = BackupData.parse(utf8.decode(bytes, allowMalformed: true));
    await _wordIds(data);
    return data;
  }

  /// Replaces the player's data with [data]. If it fails, the current data is put back.
  Future<void> restore(BackupData data, {required String appVersion}) async {
    await _wordIds(data);

    // Written under another name first, so a half-written safety copy is never used.
    final current = await capture(appVersion: appVersion);
    final temp = File('${_safetyFile.path}.tmp');
    await temp.writeAsString(current.encode(), flush: true);
    await temp.rename(_safetyFile.path);

    try {
      await _replaceAll(data);
    } catch (_) {
      try {
        await _replaceAll(current);
        await _safetyFile.delete();
      } catch (_) {
        throw const BackupException('Restore failed. Restart the app to get your data back.');
      }
      throw const BackupException('Restore failed. Your data has not changed.');
    }
    await _safetyFile.delete();
  }

  /// Undoes a restore that was cut off, for example because the app was closed. Call at launch.
  Future<void> recoverInterrupted() async {
    if (!await _safetyFile.exists()) return;
    try {
      await _replaceAll(BackupData.parse(await _safetyFile.readAsString()));
      await _safetyFile.delete();
    } catch (_) {
      // Set aside rather than retried: a later attempt would overwrite newer progress.
      await _safetyFile.rename('${_safetyFile.path}.failed');
    }
  }

  Future<Map<String, int>> _wordIds(BackupData data) async {
    final ids = {
      for (final row in await db.query('words', columns: ['id', 'word'])) row['word'] as String: row['id'] as int,
    };
    if (data.words.any((word) => !ids.containsKey(word))) {
      throw const BackupException('This backup has words this version does not know. Update the app first.');
    }
    return ids;
  }

  Future<void> _replaceAll(BackupData data) async {
    final ids = await _wordIds(data);

    await db.transaction((txn) async {
      await txn.delete('word_bank');
      await txn.delete('daily_history');
      for (final b in data.bookmarks) {
        await txn.insert('word_bank', {'word_id': ids[b['word']], 'saved_at': b['savedAt'], 'notes': b['notes']});
      }
      for (final h in data.history) {
        await txn.insert('daily_history', {
          'word_id': ids[h['word']],
          'played_date': h['date'],
          'word_length': (h['word'] as String).length,
          'solved': h['solved'] == true ? 1 : 0,
          'guesses': h['guesses'],
        });
      }
    });

    await GameStateStore.box.clear();
    await GameStateStore.box.putAll({
      for (final MapEntry(key: date, value: game) in data.savedGames.entries)
        date: {
          'targetWordId': ids[game['word']],
          'wordLength': (game['word'] as String).length,
          'submittedRows': game['submittedRows'],
          'keyEvaluations': game['keyEvaluations'],
          'status': game['status'],
        },
    });
    await StatsStore.box.clear();
    await StatsStore.box.putAll(data.stats);
    // Only the player's own choices; onboarding and data version belong to this install.
    await SettingsStore.box.putAll(data.settings);

    await GameStateStore.box.flush();
    await StatsStore.box.flush();
    await SettingsStore.box.flush();
  }
}
