import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:wordwise/core/constants/game_constants.dart';
import 'package:wordwise/data/datasources/word_sync.dart';

/// Checks the bundled answer lists, so a bad edit to words.json fails here instead of in the app.
void main() {
  final lists = jsonDecode(File('assets/data/words.json').readAsStringSync()) as Map<String, dynamic>;
  final validGuesses = File('assets/data/valid_guesses.txt')
      .readAsLinesSync()
      .map((w) => w.trim().toUpperCase())
      .where((w) => w.isNotEmpty)
      .toSet();

  const expectedLists = {'five': 5, 'six': 6};
  const requiredFields = ['word', 'part_of_speech', 'definition', 'phonetic', 'example', 'synonyms', 'difficulty'];
  const partsOfSpeech = {'noun', 'verb', 'adjective', 'adverb'};

  // Fingerprints of the first 730 words in play order. Moving, removing or replacing one changes
  // which word a day gets, so new words may only be added at the end.
  const releasedCount = 730;
  const releasedOrder = {'five': '50aca913', 'six': '1db5a7e0'};

  test('has one list per supported length', () {
    expect(lists.keys.toSet(), expectedLists.keys.toSet());
    expect(expectedLists.values.toList(), GameConstants.supportedLengths);
  });

  for (final MapEntry(key: name, value: length) in expectedLists.entries) {
    group('$name-letter list', () {
      final entries = (lists[name] as List).cast<Map<String, dynamic>>();
      final words = entries.map((e) => e['word'] as String).toList();

      test('covers two years without a repeat', () {
        expect(entries, hasLength(730));
      });

      test('released words keep their place in the schedule', () {
        final released = words.take(releasedCount).toList();
        expect(WordSync.fingerprint({'words': released}), releasedOrder[name]);
      });

      test('every word is uppercase, $length letters and unique', () {
        for (final word in words) {
          expect(word, matches(RegExp('^[A-Z]{$length}\$')), reason: word);
        }
        expect(words.toSet(), hasLength(words.length));
      });

      test('every answer is accepted as a guess', () {
        final missing = words.where((w) => !validGuesses.contains(w)).toList();
        expect(missing, isEmpty);
      });

      test('every entry has all fields with allowed values', () {
        for (final entry in entries) {
          final word = entry['word'];
          for (final field in requiredFields) {
            final value = entry[field];
            expect(value != null && value.toString().trim().isNotEmpty, isTrue, reason: '$word.$field');
          }
          expect(partsOfSpeech, contains(entry['part_of_speech']), reason: '$word');
          expect([1, 2, 3], contains(entry['difficulty']), reason: '$word');
          // IPA between slashes, always with a primary stress mark (one-syllable words too).
          expect(entry['phonetic'], matches(RegExp(r'^/.*ˈ.*/$')), reason: '$word');
        }
      });

      test('no definition gives away its word', () {
        // The definition is shown as the clue while guessing.
        for (final entry in entries) {
          final word = (entry['word'] as String).toLowerCase();
          final definition = (entry['definition'] as String).toLowerCase();
          expect(definition.contains(word), isFalse, reason: '${entry['word']}: ${entry['definition']}');
        }
      });
    });
  }
}
