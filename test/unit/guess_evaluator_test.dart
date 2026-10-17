import 'package:flutter_test/flutter_test.dart';
import 'package:wordwise/data/models/guess_result.dart';
import 'package:wordwise/features/game/logic/guess_evaluator.dart';

const c = LetterEvaluation.correct;
const w = LetterEvaluation.wrongPosition;
const a = LetterEvaluation.absent;

void main() {
  group('GuessEvaluator.evaluate', () {
    test('exact match is all correct', () {
      expect(GuessEvaluator.evaluate('BRAVE', 'BRAVE'), [c, c, c, c, c]);
    });

    test('no shared letters is all absent', () {
      expect(GuessEvaluator.evaluate('CHOMP', 'BRAVE'), [a, a, a, a, a]);
    });

    test('repeated guess letters are marked once per copy in the target', () {
      // HELLO has two Ls, so both guessed Ls are present; LLAMA's As are not in HELLO.
      expect(GuessEvaluator.evaluate('LLAMA', 'HELLO'), [w, w, a, a, a]);
      // ABIDE has one E, so only the first guessed E lights up.
      expect(GuessEvaluator.evaluate('SPEED', 'ABIDE'), [a, a, w, a, w]);
    });

    test('an exact match claims its letter before a misplaced copy can', () {
      // THERE has two Es; the final E is exact, leaving one E for the first guessed E.
      expect(GuessEvaluator.evaluate('EERIE', 'THERE'), [w, a, w, a, c]);
    });

    test('works for 6-letter words', () {
      expect(GuessEvaluator.evaluate('BANANA', 'CANVAS'), [a, c, c, w, a, a]);
    });
  });

  group('GuessEvaluator.mergeKeyEvaluations', () {
    Map<String, LetterEvaluation> merge(Map<String, LetterEvaluation> current, String guess, String target) =>
        GuessEvaluator.mergeKeyEvaluations(current, guess, GuessEvaluator.evaluate(guess, target));

    test('keys only move up from absent to misplaced to correct', () {
      var keys = merge({}, 'SLATE', 'CRANE'); // A and E correct, S L T absent
      expect(keys['S'], a);
      expect(keys['A'], c);

      keys = merge(keys, 'ACORN', 'CRANE'); // A misplaced now, but it was already correct
      expect(keys['A'], c);
      expect(keys['C'], w);

      keys = merge(keys, 'CRANE', 'CRANE');
      expect(keys['C'], c);
    });

    test('a key is never downgraded', () {
      expect(GuessEvaluator.mergeKeyEvaluations({'N': w}, 'N', [a])['N'], w);
      expect(GuessEvaluator.mergeKeyEvaluations({'N': c}, 'N', [a])['N'], c);
      expect(GuessEvaluator.mergeKeyEvaluations({'N': c}, 'N', [w])['N'], c);
    });

    test('a letter that is both absent and correct in one guess ends up correct', () {
      final keys = merge({}, 'EERIE', 'THERE');
      expect(keys['E'], c);
      expect(keys['I'], a);
    });
  });
}
