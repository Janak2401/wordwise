import '../../../data/models/guess_result.dart';

/// Scoring rules for a guess, kept free of Flutter and storage so they can be unit tested.
class GuessEvaluator {
  /// Colors each letter of [guess] against [target]. A repeated letter is only marked as
  /// present as many times as it appears in the target; exact matches claim letters first.
  static List<LetterEvaluation> evaluate(String guess, String target) {
    final len = guess.length;
    final result = List<LetterEvaluation>.filled(len, LetterEvaluation.absent);
    final targetLetters = target.split('');
    final targetTaken = List<bool>.filled(len, false);

    // Pass 1: exact matches
    for (int i = 0; i < len; i++) {
      if (guess[i] == targetLetters[i]) {
        result[i] = LetterEvaluation.correct;
        targetTaken[i] = true;
      }
    }

    // Pass 2: wrong position
    for (int i = 0; i < len; i++) {
      if (result[i] == LetterEvaluation.correct) continue;

      for (int j = 0; j < len; j++) {
        if (!targetTaken[j] && guess[i] == targetLetters[j]) {
          result[i] = LetterEvaluation.wrongPosition;
          targetTaken[j] = true;
          break;
        }
      }
    }

    return result;
  }

  /// Keyboard colors after a guess. A key only ever moves up: absent < wrongPosition < correct.
  static Map<String, LetterEvaluation> mergeKeyEvaluations(
    Map<String, LetterEvaluation> current,
    String guess,
    List<LetterEvaluation> evaluation,
  ) {
    final updated = Map<String, LetterEvaluation>.from(current);

    for (int i = 0; i < guess.length; i++) {
      final char = guess[i];
      final currentEval = updated[char] ?? LetterEvaluation.empty;
      final newEval = evaluation[i];

      if (newEval == LetterEvaluation.correct) {
        updated[char] = LetterEvaluation.correct;
      } else if (newEval == LetterEvaluation.wrongPosition &&
          currentEval != LetterEvaluation.correct) {
        updated[char] = LetterEvaluation.wrongPosition;
      } else if (newEval == LetterEvaluation.absent &&
          currentEval != LetterEvaluation.correct &&
          currentEval != LetterEvaluation.wrongPosition) {
        updated[char] = LetterEvaluation.absent;
      }
    }

    return updated;
  }
}
