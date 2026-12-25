import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wordwise/data/backup/backup_data.dart';
import 'package:wordwise/data/backup/backup_service.dart';
import 'package:wordwise/data/datasources/dictionary_db.dart';
import 'package:wordwise/data/datasources/game_state_store.dart';
import 'package:wordwise/data/datasources/settings_store.dart';
import 'package:wordwise/data/datasources/stats_store.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late Database db;
  late BackupService service;

  /// A database whose words got their ids in the order given, as separate installs may differ.
  Future<Database> openDb(List<String> words) async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 3,
        singleInstance: false,
        onCreate: (db, version) => DictionaryDatabase.createTables(db),
      ),
    );
    for (final (i, word) in words.indexed) {
      await db.insert('words', {'word': word, 'length': word.length, 'definition': 'x', 'schedule_index': i});
    }
    return db;
  }

  Future<int> idOf(Database db, String word) async =>
      (await db.query('words', where: 'word = ?', whereArgs: [word])).single['id'] as int;

  /// Two saved words, one finished and one unfinished game, and settings unlike the defaults.
  Future<void> play(Database db) async {
    final crane = await idOf(db, 'CRANE');
    final planet = await idOf(db, 'PLANET');
    await db.insert('word_bank', {'word_id': crane, 'saved_at': '2026-12-20T10:00:00.000', 'notes': 'bird'});
    await db.insert('word_bank', {'word_id': planet, 'saved_at': '2026-12-21T10:00:00.000'});
    await db.insert('daily_history', {
      'word_id': planet,
      'played_date': '2026-12-24',
      'word_length': 6,
      'solved': 1,
      'guesses': 7,
    });
    Map<String, dynamic> game(int id, String word, String status) => {
          'targetWordId': id,
          'wordLength': word.length,
          'submittedRows': [
            [
              for (final c in word.split('')) {'char': c, 'evaluation': 'correct'},
            ],
          ],
          'keyEvaluations': {word[0]: 'correct'},
          'status': status,
        };
    await GameStateStore.saveGame('2026-12-24', game(planet, 'PLANET', 'won'));
    await GameStateStore.saveGame('2026-12-25', game(crane, 'CRANE', 'playing'));
    await StatsStore.recordGameResult(won: true, guessesUsed: 7, date: DateTime(2026, 12, 24));
    await SettingsStore.setIsDarkMode(false);
    await SettingsStore.setHapticEnabled(false);
    await SettingsStore.setPreferredWordLength(6);
  }

  Future<Map<String, dynamic>> snapshot() async {
    final data = jsonDecode((await service.capture(appVersion: '1.4.0')).encode()) as Map<String, dynamic>;
    return data..remove('createdAt');
  }

  Future<void> clearHive() async {
    await GameStateStore.box.clear();
    await StatsStore.box.clear();
    await SettingsStore.box.clear();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wordwise_backup');
    Hive.init(dir.path);
    await GameStateStore.init();
    await StatsStore.init();
    await SettingsStore.init();
    db = await openDb(['CRANE', 'SLATE', 'PLANET']);
    service = BackupService(db, dir);
  });

  tearDown(() async {
    await db.close();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  File safetyFile() => File('${dir.path}/restore_safety_copy.json');

  test('a backup restores everything on a fresh install with different word ids', () async {
    await play(db);
    final before = await snapshot();
    final file = utf8.encode((await service.capture(appVersion: '1.4.0')).encode());

    // A new install: empty stores, and the same words under other ids.
    await clearHive();
    await db.close();
    db = await openDb(['PLANET', 'TRAIN', 'SLATE', 'CRANE']);
    service = BackupService(db, dir);
    await SettingsStore.setHasSeenOnboarding(true);
    await SettingsStore.setDataVersion(2);

    await service.restore(await service.read(file), appVersion: '1.4.0');

    expect(await snapshot(), before);
    expect(GameStateStore.getSavedGame('2026-12-25')!['targetWordId'], await idOf(db, 'CRANE'));
    expect(GameStateStore.getSavedGame('2026-12-25')!['wordLength'], 5);
    expect((await db.query('word_bank')).map((r) => r['word_id']),
        [await idOf(db, 'CRANE'), await idOf(db, 'PLANET')]);
    expect(StatsStore.currentStreakOn(DateTime(2026, 12, 25)), 1);
    expect(SettingsStore.hasSeenOnboarding, isTrue);
    expect(SettingsStore.dataVersion, 2);
    expect(safetyFile().existsSync(), isFalse);
  });

  test('restoring replaces newer data instead of merging it', () async {
    final empty = await service.capture(appVersion: '1.4.0');
    await play(db);
    await service.restore(empty, appVersion: '1.4.0');

    expect(await db.query('word_bank'), isEmpty);
    expect(await db.query('daily_history'), isEmpty);
    expect(GameStateStore.box.isEmpty, isTrue);
    expect(StatsStore.totalPlayed, 0);
    expect(SettingsStore.isDarkMode, isTrue);
  });

  test('unusable files are refused and change nothing', () async {
    await play(db);
    final before = await snapshot();
    final good = (await service.capture(appVersion: '1.4.0')).encode();
    String edited(void Function(Map<String, dynamic>) edit) {
      final json = jsonDecode(good) as Map<String, dynamic>;
      edit(json);
      return jsonEncode(json);
    }

    final cases = {
      'not json': ('hello', 'not a WordWise backup'),
      'cut off': (good.substring(0, good.length ~/ 2), 'not a WordWise backup'),
      'another app': ('{"app":"other"}', 'not a WordWise backup'),
      'newer format': (edited((j) => j['formatVersion'] = 2), 'newer version'),
      'missing part': (edited((j) => j.remove('stats')), 'damaged'),
      'negative count': (edited((j) => j['stats']['totalPlayed'] = -1), 'damaged'),
      'impossible date': (edited((j) => j['history'][0]['date'] = '2026-02-31'), 'damaged'),
      'word saved twice': (edited((j) => j['bookmarks'].add(j['bookmarks'][0])), 'damaged'),
      'short row': (edited((j) => j['savedGames']['2026-12-25']['submittedRows'][0].removeLast()), 'damaged'),
      'bad tile': (edited((j) => j['savedGames']['2026-12-25']['submittedRows'][0][0]['evaluation'] = 'x'), 'damaged'),
      'unknown word': (edited((j) => j['bookmarks'][0]['word'] = 'ZZZZZ'), 'does not know'),
    };
    for (final MapEntry(key: name, value: (text, message)) in cases.entries) {
      await expectLater(
        service.read(utf8.encode(text)),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains(message))),
        reason: name,
      );
    }
    await expectLater(service.read([0xff, 0xd8, 0x00]), throwsA(isA<BackupException>()));
    expect(await snapshot(), before);
  });

  test('a restore that fails midway puts the current data back', () async {
    await play(db);
    final before = await snapshot();
    final good = await service.read(utf8.encode((await service.capture(appVersion: '1.4.0')).encode()));
    // The database part succeeds, then Hive cannot store this value.
    final failing = BackupData(
      createdAt: good.createdAt,
      appVersion: good.appVersion,
      settings: good.settings,
      stats: {'totalPlayed': Object()},
      bookmarks: const [],
      history: const [],
      savedGames: const {},
    );

    await expectLater(
      service.restore(failing, appVersion: '1.4.0'),
      throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('has not changed'))),
    );
    expect(await snapshot(), before);
    expect(safetyFile().existsSync(), isFalse);
  });

  test('a restore cut off by closing the app is undone at the next launch', () async {
    await play(db);
    final before = await snapshot();
    // State left behind: safety copy on disk, data half replaced.
    await safetyFile().writeAsString((await service.capture(appVersion: '1.4.0')).encode());
    await db.delete('word_bank');
    await StatsStore.box.clear();

    await service.recoverInterrupted();
    expect(await snapshot(), before);
    expect(safetyFile().existsSync(), isFalse);

    // Nothing to undo on later launches.
    await db.delete('word_bank');
    await service.recoverInterrupted();
    expect(await db.query('word_bank'), isEmpty);
  });

  test('an unreadable safety copy never blocks launch or gets used later', () async {
    await play(db);
    final before = await snapshot();
    await safetyFile().writeAsString('{');
    await service.recoverInterrupted();
    expect(await snapshot(), before);
    expect(safetyFile().existsSync(), isFalse);
  });
}
