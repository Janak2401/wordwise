import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:wordwise/data/datasources/stats_store.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wordwise_stats');
    Hive.init(dir.path);
    await StatsStore.init();
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  DateTime day(int d) => DateTime(2026, 3, d);

  test('consecutive wins build a streak, including across a clock change', () async {
    // US clocks change on 8 March 2026.
    await StatsStore.recordGameResult(won: true, guessesUsed: 3, date: day(7));
    await StatsStore.recordGameResult(won: true, guessesUsed: 4, date: day(8));
    await StatsStore.recordGameResult(won: true, guessesUsed: 2, date: day(9));
    expect(StatsStore.currentStreakOn(day(9)), 3);
    expect(StatsStore.maxStreak, 3);
  });

  test('a second result on the same day is ignored', () async {
    await StatsStore.recordGameResult(won: true, guessesUsed: 3, date: day(7));
    await StatsStore.recordGameResult(won: false, guessesUsed: 6, date: day(7));
    expect(StatsStore.totalPlayed, 1);
    expect(StatsStore.totalWon, 1);
    expect(StatsStore.currentStreakOn(day(7)), 1);
  });

  test('the streak still shows the next day and breaks after a missed day', () async {
    await StatsStore.recordGameResult(won: true, guessesUsed: 3, date: day(7));
    expect(StatsStore.currentStreakOn(day(8)), 1);
    expect(StatsStore.currentStreakOn(day(9)), 0);
  });

  test('a win after a gap restarts at 1 and keeps the max streak', () async {
    await StatsStore.recordGameResult(won: true, guessesUsed: 3, date: day(7));
    await StatsStore.recordGameResult(won: true, guessesUsed: 3, date: day(8));
    await StatsStore.recordGameResult(won: true, guessesUsed: 3, date: day(11));
    expect(StatsStore.currentStreakOn(day(11)), 1);
    expect(StatsStore.maxStreak, 2);
  });

  test('a loss resets the streak and is not added to the distribution', () async {
    await StatsStore.recordGameResult(won: true, guessesUsed: 2, date: day(7));
    await StatsStore.recordGameResult(won: false, guessesUsed: 6, date: day(8));
    expect(StatsStore.currentStreakOn(day(8)), 0);
    await StatsStore.recordGameResult(won: true, guessesUsed: 7, date: day(9));
    expect(StatsStore.currentStreakOn(day(9)), 1);

    expect(StatsStore.totalPlayed, 3);
    expect(StatsStore.totalWon, 2);
    expect(StatsStore.guessDistribution, [0, 1, 0, 0, 0, 0, 1]);
  });

  test('no games means no streak and an empty 7-slot distribution', () {
    expect(StatsStore.currentStreakOn(day(7)), 0);
    expect(StatsStore.guessDistribution, List.filled(7, 0));
  });

  test('an old 8-slot distribution is trimmed to 7', () async {
    await StatsStore.box.put('guessDistribution', [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(StatsStore.guessDistribution, [1, 2, 3, 4, 5, 6, 7]);
  });
}
