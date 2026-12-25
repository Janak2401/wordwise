import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wordwise/core/constants/game_constants.dart';
import 'package:wordwise/data/datasources/dictionary_db.dart';
import 'package:wordwise/data/datasources/word_sync.dart';

Map<String, dynamic> _entry(String word, [String? definition]) => {
      'word': word,
      'part_of_speech': 'noun',
      'definition': definition ?? 'Definition of ${word.toLowerCase()}',
      'phonetic': '/x/',
      'example': 'An example.',
      'synonyms': 'a, b',
      'difficulty': 2,
    };

Map<String, dynamic> _lists(List<Map<String, dynamic>> five, [List<Map<String, dynamic>>? six]) => {
      'five': five,
      'six': six ?? [_entry('PLANET')],
    };

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 3,
        singleInstance: false,
        onCreate: (db, version) => DictionaryDatabase.createTables(db),
      ),
    );
  });

  tearDown(() => db.close());

  Future<Map<String, Object?>> row(String word) async =>
      (await db.query('words', where: 'word = ?', whereArgs: [word])).single;

  Future<int> bookmark(String word) async {
    final id = (await row(word))['id'] as int;
    await db.insert('word_bank', {'word_id': id, 'saved_at': '2026-10-17T10:00:00'});
    return id;
  }

  Future<List<String>> bookmarkedDefinitions() async {
    final rows = await db.rawQuery(
      'SELECT w.definition FROM word_bank wb JOIN words w ON wb.word_id = w.id',
    );
    return rows.map((r) => r['definition'] as String).toList();
  }

  final v1 = _lists([_entry('CRANE'), _entry('SLATE'), _entry('TRAIN')]);

  test('a first sync adds every word in schedule order', () async {
    expect(await WordSync.syncIfChanged(db, v1), isTrue);

    expect(await db.query('words'), hasLength(4));
    expect((await row('CRANE'))['schedule_index'], 0);
    expect((await row('TRAIN'))['schedule_index'], 2);
    expect((await row('PLANET'))['schedule_index'], 0);
    expect((await row('PLANET'))['length'], 6);
  });

  test('an unchanged list is not synced again', () async {
    await WordSync.syncIfChanged(db, v1);
    expect(await WordSync.syncIfChanged(db, _lists([_entry('CRANE'), _entry('SLATE'), _entry('TRAIN')])), isFalse);
  });

  test('edits update words in place, keeping ids and bookmarks', () async {
    await WordSync.syncIfChanged(db, v1);
    final slateId = await bookmark('SLATE');

    // New definition for SLATE, and TRAIN moved to the front.
    final v2 = _lists([_entry('TRAIN'), _entry('CRANE'), _entry('SLATE', 'A flat grey rock')]);
    expect(await WordSync.syncIfChanged(db, v2), isTrue);

    expect((await row('SLATE'))['id'], slateId);
    expect((await row('SLATE'))['definition'], 'A flat grey rock');
    expect((await row('TRAIN'))['schedule_index'], 0);
    expect(await bookmarkedDefinitions(), ['A flat grey rock']);
  });

  test('a word removed from the list is kept but leaves the schedule', () async {
    await WordSync.syncIfChanged(db, v1);
    await bookmark('SLATE');

    await WordSync.syncIfChanged(db, _lists([_entry('CRANE'), _entry('TRAIN')]));

    expect((await row('SLATE'))['schedule_index'] as int, isNegative);
    expect(await bookmarkedDefinitions(), ['Definition of slate']);

    // Only the two scheduled words come up, in order, wrapping around.
    final epoch = GameConstants.scheduleEpoch;
    final picks = [
      for (var day = 0; day < 4; day++)
        (await DictionaryDatabase.dailyWord(db, DateTime(epoch.year, epoch.month, epoch.day + day), 5))?.word,
    ];
    expect(picks, ['CRANE', 'TRAIN', 'CRANE', 'TRAIN']);
  });

  test('a new word is added', () async {
    await WordSync.syncIfChanged(db, v1);
    await WordSync.syncIfChanged(db, _lists([_entry('CRANE'), _entry('SLATE'), _entry('TRAIN'), _entry('STORM')]));
    expect((await row('STORM'))['schedule_index'], 3);
  });

  test('a failed sync leaves the previous content untouched', () async {
    await WordSync.syncIfChanged(db, v1);

    // The CRANE edit comes first, then SLATE breaks the NOT NULL rule on definition.
    final broken = _lists([
      _entry('CRANE', 'Changed definition'),
      {..._entry('SLATE'), 'definition': null},
      _entry('TRAIN'),
    ]);
    await expectLater(WordSync.syncIfChanged(db, broken), throwsA(anything));

    expect((await row('CRANE'))['definition'], 'Definition of crane');
    expect((await row('SLATE'))['schedule_index'], 1);
    // The stored fingerprint still matches v1, so nothing re-syncs.
    expect(await WordSync.syncIfChanged(db, v1), isFalse);
  });

  test('upgrading a version 2 database keeps every id, schedule slot and bookmark', () async {
    // Rebuild what a phone on version 2 has: the tables without `meta`, filled from words.json
    // the way the old seeding did, plus some bookmarks and history.
    final lists = jsonDecode(File('assets/data/words.json').readAsStringSync()) as Map<String, dynamic>;
    await db.execute('DROP TABLE meta');
    final batch = db.batch();
    for (final list in lists.values) {
      final entries = list as List;
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i] as Map<String, dynamic>;
        batch.insert('words', {
          'word': e['word'],
          'length': (e['word'] as String).length,
          'definition': e['definition'],
          'phonetic': e['phonetic'],
          'part_of_speech': e['part_of_speech'],
          'example': e['example'],
          'synonyms': e['synonyms'],
          'difficulty': e['difficulty'],
          'schedule_index': i,
        });
      }
    }
    await batch.commit(noResult: true);
    final firstFive = (lists['five'] as List).first['word'] as String;
    final firstSix = (lists['six'] as List).first['word'] as String;
    final bookmarkedId = await bookmark(firstFive);
    await bookmark(firstSix);
    await db.insert('daily_history', {
      'word_id': bookmarkedId,
      'played_date': '2026-10-16',
      'word_length': 5,
      'solved': 1,
      'guesses': 3,
    });

    Future<List<Map<String, Object?>>> snapshot() =>
        db.query('words', columns: ['id', 'word', 'schedule_index', 'definition'], orderBy: 'id');
    final before = await snapshot();

    await DictionaryDatabase.upgradeTables(db, 2, 3);
    expect(await WordSync.syncIfChanged(db, lists), isTrue);

    expect(await snapshot(), before);
    expect(await db.query('word_bank'), hasLength(2));
    expect((await db.query('daily_history')).single['word_id'], bookmarkedId);
    expect(await WordSync.syncIfChanged(db, lists), isFalse);
  });

  test('adding the second year keeps ids, bookmarks and every word of the first year', () async {
    final full = jsonDecode(File('assets/data/words.json').readAsStringSync()) as Map<String, dynamic>;
    final firstYear = {for (final e in full.entries) e.key: (e.value as List).take(365).toList()};
    final epoch = GameConstants.scheduleEpoch;
    Future<List<int?>> dailyIds(int from, int to) async => [
          for (var day = from; day < to; day++)
            for (final length in GameConstants.supportedLengths)
              (await DictionaryDatabase.dailyWord(db, DateTime(epoch.year, epoch.month, epoch.day + day), length))?.id,
        ];

    await WordSync.syncIfChanged(db, firstYear);
    await bookmark((firstYear['five']!.first as Map)['word'] as String);
    final before = await dailyIds(0, 365);

    expect(await WordSync.syncIfChanged(db, full), isTrue);

    expect(await dailyIds(0, 365), before);
    expect(await db.query('word_bank'), hasLength(1));
    // The second year is all new words, and the schedule only wraps after it.
    final secondYear = await dailyIds(365, 730);
    expect(secondYear.toSet().intersection(before.toSet()), isEmpty);
    expect(await dailyIds(730, 731), before.take(2));
  });

  test('the fingerprint ignores formatting but not content', () {
    final reformatted = jsonDecode(const JsonEncoder.withIndent('    ').convert(v1)) as Map<String, dynamic>;
    expect(WordSync.fingerprint(reformatted), WordSync.fingerprint(v1));
    expect(
      WordSync.fingerprint(_lists([_entry('CRANE'), _entry('SLATE', 'x'), _entry('TRAIN')])),
      isNot(WordSync.fingerprint(v1)),
    );
  });
}
