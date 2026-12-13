import 'dart:math';

import '../models/content.dart';

enum QuestionKind {
  /// Hear a recording, choose the matching picture.
  listenPickImage,

  /// Hear a recording, choose the English meaning.
  listenPickMeaning,

  /// Read the meaning, listen to the options and choose the right recording.
  meaningPickAudio,
}

enum Difficulty {
  easy('Easy', 3, 'assets/images/easy_level.png'),
  medium('Medium', 4, 'assets/images/medium_level.png'),
  hard('Hard', 6, 'assets/images/hard_level.png');

  final String label;
  final int options;
  final String image;
  const Difficulty(this.label, this.options, this.image);
}

class QuizQuestion {
  final QuestionKind kind;
  final LearningItem answer;
  final List<LearningItem> options;
  const QuizQuestion(this.kind, this.answer, this.options);
}

/// Builds multiple-choice questions. Questions never need Kirikeni text: the
/// learner always matches a native recording to a meaning, picture or vice versa.
class QuizEngine {
  final Random _random;
  QuizEngine([Random? random]) : _random = random ?? Random();

  /// [targets] are the items being tested; [pool] supplies distractors
  /// (usually the whole topic, or everything for mixed quizzes).
  List<QuizQuestion> build({
    required List<LearningItem> targets,
    required List<LearningItem> pool,
    int count = 10,
    Difficulty difficulty = Difficulty.medium,
    Set<QuestionKind> kinds = const {...QuestionKind.values},
  }) {
    final usable = targets.where((t) => t.audio.isNotEmpty).toList()..shuffle(_random);
    final questions = <QuizQuestion>[];
    for (final target in usable) {
      if (questions.length >= count) break;
      final q = _question(target, pool, difficulty, kinds);
      if (q != null) questions.add(q);
    }
    return questions;
  }

  QuizQuestion? _question(LearningItem target, List<LearningItem> pool, Difficulty d, Set<QuestionKind> kinds) {
    final candidates = kinds.toList()..shuffle(_random);
    for (final kind in candidates) {
      final needsImage = kind == QuestionKind.listenPickImage;
      if (needsImage && !target.hasImage) continue;
      final distractors = _distractors(target, pool, d.options - 1, needsImage: needsImage);
      if (distractors.length < min(2, d.options - 1)) continue;
      final options = [target, ...distractors]..shuffle(_random);
      return QuizQuestion(kind, target, options);
    }
    return null;
  }

  List<LearningItem> _distractors(LearningItem target, List<LearningItem> pool, int n, {required bool needsImage}) {
    final seen = {target.english.toLowerCase()};
    final images = {target.image};
    // Prefer same-type items (letters with letters, phrases with phrases) so the answer is not obvious.
    final sameType = <LearningItem>[];
    final other = <LearningItem>[];
    for (final p in pool) {
      if (p.id == target.id || p.audio.isEmpty) continue;
      if (needsImage && (!p.hasImage)) continue;
      (p.type == target.type ? sameType : other).add(p);
    }
    sameType.shuffle(_random);
    other.shuffle(_random);
    final out = <LearningItem>[];
    for (final p in [...sameType, ...other]) {
      if (out.length >= n) break;
      if (!seen.add(p.english.toLowerCase())) continue;
      if (needsImage && !images.add(p.image)) continue;
      out.add(p);
    }
    return out;
  }
}
