import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kirikeni_okwein/data/app_state.dart';
import 'package:kirikeni_okwein/data/content_repository.dart';
import 'package:kirikeni_okwein/services/content_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

ContentRepository loadContent() => ContentRepository.fromJson(
    jsonDecode(File('assets/content/content.json').readAsStringSync()) as Map<String, dynamic>);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('backup and sync merge', () {
    test('a backup code restores progress on a fresh phone', () async {
      final phoneA = AppState(await SharedPreferences.getInstance())
        ..completeOnboarding(name: 'Ibim', goal: 30)
        ..completeLesson('alphabet_1', ['a', 'b'])
        ..toggleFavourite('a');
      final code = phoneA.exportBackup();
      expect(code, startsWith('KIRIKENI1:'));

      SharedPreferences.setMockInitialValues({});
      final phoneB = AppState(await SharedPreferences.getInstance());
      expect(phoneB.importBackup('  $code\n'), isTrue, reason: 'whitespace from chat apps is ignored');
      expect(phoneB.xp, phoneA.xp);
      expect(phoneB.learnerName, 'Ibim');
      expect(phoneB.completedLessons, {'alphabet_1'});
      expect(phoneB.favourites, {'a'});
      expect(phoneB.progress.keys, containsAll(['a', 'b']));
    });

    test('invalid codes are rejected without changing anything', () async {
      final s = AppState(await SharedPreferences.getInstance());
      expect(s.importBackup('hello'), isFalse);
      expect(s.importBackup('KIRIKENI1:not-base64!!'), isFalse);
      expect(s.xp, 0);
    });

    test('merging keeps the best of both phones', () async {
      final s = AppState(await SharedPreferences.getInstance())
        ..completeLesson('numbers_1', ['n_one'])
        ..recordAnswer('n_one', true);
      final mine = s.progress['n_one']!.seen;
      s.mergeProgress({
        'xp': 500,
        'lessons': ['family_1'],
        'favourites': ['dog'],
        'progress': {
          'n_one': {'b': 1, 'd': 0, 's': 0, 'c': 0}, // practised less: ignored
          'dog': {'b': 3, 'd': s.today + 4, 's': 5, 'c': 4},
        },
        'xpByDay': {'${s.today}': 999},
      });
      expect(s.xp, 500);
      expect(s.completedLessons, containsAll(['numbers_1', 'family_1']));
      expect(s.favourites, {'dog'});
      expect(s.progress['n_one']!.seen, mine);
      expect(s.progress['dog']!.box, 3);
      expect(s.xpToday, 999);
    });
  });

  group('content editor', () {
    test('edits apply immediately and survive a restart', () async {
      final prefs = await SharedPreferences.getInstance();
      final content = loadContent();
      final editor = ContentEditor(content, prefs);
      final published = await editor.save('dog', english: 'Dog', kirikeni: 'test-spelling', note: 'A note');
      expect(published, isFalse, reason: 'not an approved editor, so saved locally only');
      expect(content.item('dog')!.kirikeni, 'test-spelling');
      expect(content.item('dog')!.note, 'A note');
      expect(content.original('dog')!.kirikeni, '');

      final reopened = loadContent();
      ContentEditor(reopened, prefs);
      expect(reopened.item('dog')!.kirikeni, 'test-spelling');
    });

    test('changing the English label keeps the original for reference', () async {
      final content = loadContent();
      final editor = ContentEditor(content, await SharedPreferences.getInstance());
      await editor.save('anikanika', english: 'Corrected label', kirikeni: '', note: '');
      expect(content.item('anikanika')!.english, 'Corrected label');
      expect(content.original('anikanika')!.english, 'Anikanika');
      expect(content.search('corrected').map((i) => i.id), contains('anikanika'));
      editor.discardLocal();
      expect(content.item('anikanika')!.english, 'Anikanika');
    });

    test('CSV export and import round-trip, including quotes and commas', () async {
      final prefs = await SharedPreferences.getInstance();
      final a = ContentEditor(loadContent(), prefs);
      await a.save('cat', english: 'Cat', kirikeni: 'x, "y"', note: 'line one');
      final csv = a.exportCsv();
      expect(csv.split('\n').first, 'id,topic,english,kirikeni,reviewed_by,english_override,note');

      SharedPreferences.setMockInitialValues({});
      final content = loadContent();
      final b = ContentEditor(content, await SharedPreferences.getInstance());
      expect(b.importCsv(csv), 1);
      expect(content.item('cat')!.kirikeni, 'x, "y"');
      expect(content.item('cat')!.note, 'line one');
      expect(b.importCsv('nonsense'), 0);
    });
  });

  test('video lessons point at real topics', () {
    final content = loadContent();
    expect(content.videos.length, 14);
    for (final v in content.videos) {
      if (v.topicId != null) expect(content.topic(v.topicId!), isNotNull, reason: v.title);
      expect(v.url.host, 'www.youtube.com');
    }
    expect(content.videosFor('tones').length, 2);
    expect(content.videosFor('alphabet').single.id, 'VoEsaM0CesI');
  });
}
