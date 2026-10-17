import 'package:flutter_test/flutter_test.dart';
import 'package:wordwise/core/constants/game_constants.dart';

void main() {
  test('guess limits per length', () {
    expect(GameConstants.supportedLengths, [5, 6]);
    expect(GameConstants.getMaxGuesses(5), 6);
    expect(GameConstants.getMaxGuesses(6), 7);
    expect(GameConstants.maxGuessesOverall, 7);
  });

  group('dayNumber', () {
    final epoch = GameConstants.scheduleEpoch;

    test('is 0 on the epoch and ignores the time of day', () {
      expect(GameConstants.dayNumber(DateTime(epoch.year, epoch.month, epoch.day)), 0);
      expect(GameConstants.dayNumber(DateTime(epoch.year, epoch.month, epoch.day, 23, 59)), 0);
      expect(GameConstants.dayNumber(DateTime(epoch.year, epoch.month, epoch.day + 1, 0, 1)), 1);
    });

    test('adjacent days stay 1 apart across daylight-saving changes', () {
      // US and EU clock changes in 2026 and 2027.
      for (final day in [DateTime(2026, 11, 1), DateTime(2026, 10, 25), DateTime(2027, 3, 14), DateTime(2027, 3, 28)]) {
        final before = DateTime(day.year, day.month, day.day - 1);
        final after = DateTime(day.year, day.month, day.day + 1);
        expect(GameConstants.dayNumber(day) - GameConstants.dayNumber(before), 1, reason: '$day');
        expect(GameConstants.dayNumber(after) - GameConstants.dayNumber(day), 1, reason: '$day');
      }
    });
  });

  group('scheduleIndex', () {
    final epoch = GameConstants.scheduleEpoch;
    DateTime plusDays(int n) => DateTime(epoch.year, epoch.month, epoch.day + n);

    test('starts at 0 and wraps after count days', () {
      expect(GameConstants.scheduleIndex(plusDays(0), 365), 0);
      expect(GameConstants.scheduleIndex(plusDays(1), 365), 1);
      expect(GameConstants.scheduleIndex(plusDays(364), 365), 364);
      expect(GameConstants.scheduleIndex(plusDays(365), 365), 0);
    });

    test('stays in range before the epoch', () {
      expect(GameConstants.scheduleIndex(plusDays(-1), 365), 364);
      expect(GameConstants.scheduleIndex(plusDays(-400), 365), 330);
    });
  });

  test('dateKey is zero-padded yyyy-mm-dd', () {
    expect(GameConstants.dateKey(DateTime(2026, 1, 5, 18, 30)), '2026-01-05');
    expect(GameConstants.dateKey(DateTime(2026, 12, 31)), '2026-12-31');
  });
}
