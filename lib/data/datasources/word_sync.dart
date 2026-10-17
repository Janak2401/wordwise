import 'dart:convert';
import 'package:sqflite/sqflite.dart';

/// Keeps the `words` table in line with the bundled word lists without deleting anything.
///
/// Words are matched by their text and updated in place, so their ids (and the bookmarks,
/// history and saved games pointing at them) never change. A word dropped from the lists keeps
/// its row but leaves the daily schedule (`schedule_index` < 0).
class WordSync {
  static const String _hashKey = 'words_hash';

  /// Syncs only when [lists] differ from the last successful sync. Returns whether it synced.
  /// Runs in one transaction: if anything fails, the previous content stays untouched.
  static Future<bool> syncIfChanged(Database db, Map<String, dynamic> lists) async {
    final hash = fingerprint(lists);
    if (await _storedHash(db) == hash) return false;

    await db.transaction((txn) async {
      await _sync(txn, lists);
      await txn.insert(
        'meta',
        {'key': _hashKey, 'value': hash},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    return true;
  }

  /// FNV-1a hash of the lists' JSON, so formatting and line endings don't count as changes.
  static String fingerprint(Map<String, dynamic> lists) {
    var hash = 0x811c9dc5;
    for (final unit in jsonEncode(lists).codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static Future<String?> _storedHash(Database db) async {
    final rows = await db.query('meta', where: 'key = ?', whereArgs: [_hashKey]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  static Future<void> _sync(Transaction txn, Map<String, dynamic> lists) async {
    // Take everything off the schedule first; -id keeps the (length, schedule_index) index unique.
    await txn.rawUpdate('UPDATE words SET schedule_index = -id');

    // Update-then-insert instead of an UPSERT, which older Android SQLite versions lack.
    for (final list in lists.values) {
      final entries = list as List<dynamic>;
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i] as Map<String, dynamic>;
        final word = (entry['word'] as String).trim().toUpperCase();
        final values = {
          'length': word.length,
          'definition': entry['definition'],
          'phonetic': entry['phonetic'],
          'part_of_speech': entry['part_of_speech'],
          'example': entry['example'],
          'synonyms': entry['synonyms'],
          'difficulty': entry['difficulty'] ?? 1,
          'schedule_index': i,
        };
        final updated = await txn.update('words', values, where: 'word = ?', whereArgs: [word]);
        if (updated == 0) {
          await txn.insert('words', {'word': word, ...values});
        }
      }
    }
  }
}
