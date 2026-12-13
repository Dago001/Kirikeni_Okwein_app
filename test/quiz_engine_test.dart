import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kirikeni_okwein/data/content_repository.dart';
import 'package:kirikeni_okwein/services/quiz_engine.dart';

void main() {
  final content = ContentRepository.fromJson(
      jsonDecode(File('assets/content/content.json').readAsStringSync()) as Map<String, dynamic>);
  final engine = QuizEngine(Random(42));

  test('questions have the requested number of distinct options including the answer', () {
    for (final d in Difficulty.values) {
      final items = content.topicItems('animals');
      final qs = engine.build(targets: items, pool: items, count: 10, difficulty: d);
      expect(qs.length, 10);
      for (final q in qs) {
        expect(q.options.length, d.options);
        expect(q.options.map((o) => o.id), contains(q.answer.id));
        expect(q.options.map((o) => o.english.toLowerCase()).toSet().length, q.options.length);
      }
    }
  });

  test('picture questions only use items with pictures', () {
    final pool = content.allItems.toList();
    final qs = engine.build(targets: pool, pool: pool, count: 20, kinds: {QuestionKind.listenPickImage});
    expect(qs, isNotEmpty);
    for (final q in qs) {
      expect(q.options.every((o) => o.hasImage), isTrue);
      expect(q.options.map((o) => o.image).toSet().length, q.options.length);
    }
  });

  test('small topics still produce quizzes', () {
    final fishing = content.topicItems('fishing');
    final qs = engine.build(targets: fishing, pool: fishing, count: 10, difficulty: Difficulty.hard);
    expect(qs.length, fishing.length);
  });
}
