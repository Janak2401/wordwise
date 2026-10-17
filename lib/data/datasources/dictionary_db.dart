import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/game_constants.dart';
import '../models/word.dart';
import '../models/bookmarked_word.dart';
import 'word_sync.dart';

class DictionaryDatabase {
  static final DictionaryDatabase instance = DictionaryDatabase._init();
  static Database? _database;

  static const int _schemaVersion = 3;
  static const String _wordsAsset = 'assets/data/words.json';

  DictionaryDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('wordwise_dict.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getApplicationDocumentsDirectory();
    final path = '${dbPath.path}/$filePath';

    final db = await openDatabase(
      path,
      version: _schemaVersion,
      onCreate: (db, version) => createTables(db),
      onUpgrade: upgradeTables,
    );

    // Fills a new database and applies word list edits in place; skipped when nothing changed.
    final lists = jsonDecode(await rootBundle.loadString(_wordsAsset)) as Map<String, dynamic>;
    await WordSync.syncIfChanged(db, lists);
    return db;
  }

  /// Creates the full current schema on an empty database. The words themselves come from [WordSync].
  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE words (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word TEXT NOT NULL UNIQUE,
        length INTEGER NOT NULL,
        definition TEXT NOT NULL,
        phonetic TEXT,
        part_of_speech TEXT,
        example TEXT,
        synonyms TEXT,
        difficulty INTEGER NOT NULL DEFAULT 1,
        category TEXT,
        schedule_index INTEGER NOT NULL
      )
    ''');

    await db.execute('CREATE UNIQUE INDEX idx_words_schedule ON words(length, schedule_index)');

    await db.execute('''
      CREATE TABLE word_bank (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word_id INTEGER NOT NULL REFERENCES words(id),
        saved_at TEXT NOT NULL,
        notes TEXT,
        UNIQUE(word_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE daily_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word_id INTEGER NOT NULL REFERENCES words(id),
        played_date TEXT NOT NULL UNIQUE,
        word_length INTEGER NOT NULL,
        solved INTEGER NOT NULL DEFAULT 0,
        guesses INTEGER,
        time_spent INTEGER
      )
    ''');

    await db.execute('CREATE INDEX idx_daily_date ON daily_history(played_date)');

    await _createMetaTable(db);
  }

  static Future<void> _createMetaTable(DatabaseExecutor db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)');
  }

  /// Moves an older schema to the current one. Only version 1 data is discarded.
  static Future<void> upgradeTables(DatabaseExecutor db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Version 1 had a different word table and no saved data worth keeping.
      await db.execute('DROP TABLE IF EXISTS word_bank');
      await db.execute('DROP TABLE IF EXISTS daily_history');
      await db.execute('DROP TABLE IF EXISTS words');
      await createTables(db);
      return;
    }
    if (oldVersion < 3) {
      // Adds the table holding the word list fingerprint; existing data is kept.
      await _createMetaTable(db);
    }
  }

  Future<Word?> getWordById(int id) async {
    final db = await instance.database;
    final maps = await db.query(
      'words',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return Word.fromMap(maps.first);
    }
    return null;
  }

  Future<Word?> getWordByExactString(String wordStr) async {
    final db = await instance.database;
    final maps = await db.query(
      'words',
      where: 'word = ?',
      whereArgs: [wordStr.toUpperCase()],
    );

    if (maps.isNotEmpty) {
      return Word.fromMap(maps.first);
    }
    return null;
  }

  Future<bool> isValidWord(String wordStr) async {
    final db = await instance.database;
    final maps = await db.query(
      'words',
      columns: ['id'],
      where: 'word = ?',
      whereArgs: [wordStr.toUpperCase()],
    );
    return maps.isNotEmpty;
  }

  /// The scheduled word of [length] for [date]. Every device gets the same word on the same day.
  Future<Word?> getDailyWordForDate(DateTime date, int length) async {
    return dailyWord(await instance.database, date, length);
  }

  /// Picks from scheduled words only; words dropped from the lists have a negative index.
  static Future<Word?> dailyWord(DatabaseExecutor db, DateTime date, int length) async {
    final count = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM words WHERE length = ? AND schedule_index >= 0',
            [length],
          ),
        ) ??
        0;
    if (count == 0) return null;

    final index = GameConstants.scheduleIndex(date, count);
    final maps = await db.query(
      'words',
      where: 'length = ? AND schedule_index = ?',
      whereArgs: [length, index],
    );

    if (maps.isNotEmpty) {
      return Word.fromMap(maps.first);
    }
    return null;
  }

  /// Stores the finished game for [date]; one row per day.
  Future<void> recordDailyResult({
    required DateTime date,
    required int wordId,
    required int wordLength,
    required bool solved,
    required int guesses,
  }) async {
    final db = await instance.database;
    await db.insert(
      'daily_history',
      {
        'word_id': wordId,
        'played_date': GameConstants.dateKey(date),
        'word_length': wordLength,
        'solved': solved ? 1 : 0,
        'guesses': guesses,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<bool> bookmarkWord(int wordId) async {
    final db = await instance.database;
    try {
      await db.insert(
        'word_bank',
        {
          'word_id': wordId,
          'saved_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> removeBookmark(int wordId) async {
    final db = await instance.database;
    final count = await db.delete(
      'word_bank',
      where: 'word_id = ?',
      whereArgs: [wordId],
    );
    return count > 0;
  }

  Future<bool> isBookmarked(int wordId) async {
    final db = await instance.database;
    final maps = await db.query(
      'word_bank',
      where: 'word_id = ?',
      whereArgs: [wordId],
    );
    return maps.isNotEmpty;
  }

  Future<List<BookmarkedWord>> getBookmarkedWords() async {
    final db = await instance.database;
    final results = await db.rawQuery('''
      SELECT
        wb.id as bookmark_id,
        wb.word_id,
        wb.saved_at,
        w.id,
        w.word,
        w.length,
        w.definition,
        w.phonetic,
        w.part_of_speech,
        w.example,
        w.synonyms,
        w.difficulty,
        w.category
      FROM word_bank wb
      JOIN words w ON wb.word_id = w.id
      ORDER BY wb.saved_at DESC
    ''');

    return results.map((row) {
      final word = Word.fromMap(row);
      return BookmarkedWord(
        id: row['bookmark_id'] as int,
        wordId: row['word_id'] as int,
        savedAt: DateTime.parse(row['saved_at'] as String),
        word: word,
      );
    }).toList();
  }
}
