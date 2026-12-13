import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kirikeni_okwein/data/content_repository.dart';
import 'package:kirikeni_okwein/models/content.dart';

void main() {
  final json = jsonDecode(File('assets/content/content.json').readAsStringSync()) as Map<String, dynamic>;
  final content = ContentRepository.fromJson(json);

  test('content loads topics, lessons and items', () {
    expect(content.topics.length, greaterThan(20));
    expect(content.itemCount, greaterThan(1000));
    for (final t in content.topics) {
      expect(t.lessons, isNotEmpty, reason: t.id);
      for (final id in t.itemIds) {
        expect(content.item(id), isNotNull, reason: '${t.id} references missing item $id');
      }
    }
  });

  test('every item belongs to exactly one lesson', () {
    final seen = <String>{};
    for (final t in content.topics) {
      for (final id in t.itemIds) {
        expect(seen.add(id), isTrue, reason: 'duplicate $id');
      }
    }
    expect(seen.length, content.itemCount);
  });

  test('every referenced media file exists', () {
    final paths = <String>{
      for (final t in content.topics) t.icon,
      for (final i in content.allItems) ...[i.audio, ...i.sentences, ...i.altAudio, if (i.hasImage) i.image],
      ...content.sounds.values,
    };
    final missing = paths.where((p) => !File(p).existsSync()).toList();
    expect(missing, isEmpty);
  });

  test('alphabet keeps the special Wakirike letters', () {
    final glyphs = content.topicItems('alphabet').map((i) => i.glyph).toList();
    expect(glyphs, containsAll(['Ḅ ḅ', 'Ḍ ḍ', 'Ẹ ẹ', 'Ị ị', 'Ñ ñ', 'Ọ ọ', 'Ụ ụ']));
    expect(content.topicItems('alphabet').every((i) => i.type == ItemType.letter), isTrue);
  });

  test('search ranks prefix matches first', () {
    final results = content.search('fish');
    expect(results, isNotEmpty);
    expect(results.first.english.toLowerCase().startsWith('fish'), isTrue);
    expect(content.search('   '), isEmpty);
  });

  test('nextLesson continues into the next topic', () {
    final last = content.topics.first.lessons.last;
    expect(content.nextLesson(last.id)?.topicId, content.topics[1].id);
  });
}
