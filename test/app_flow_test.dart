import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kirikeni_okwein/data/app_state.dart';
import 'package:kirikeni_okwein/data/content_repository.dart';
import 'package:kirikeni_okwein/main.dart';
import 'package:kirikeni_okwein/services/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records requests instead of using the audio plugin, which is unavailable in tests.
class FakeAudio extends AudioService {
  final played = <String>[];
  @override
  Future<void> play(String asset, {double? rate}) async => played.add(asset);
  @override
  Future<void> stop() async {}
  @override
  Future<void> effect(String name) async {}
}

void main() {
  final content = ContentRepository.fromJson(
      jsonDecode(File('assets/content/content.json').readAsStringSync()) as Map<String, dynamic>);

  void phoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
  }

  testWidgets('onboarding, first lesson and completion', (tester) async {
    phoneSize(tester);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance());
    final audio = FakeAudio();
    await tester.pumpWidget(KirikeniApp(state: state, content: content, audio: audio));

    expect(find.text('Kirikeni Okwèin'), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ibim');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start learning'));
    await tester.pumpAndSettle();

    expect(state.onboarded, isTrue);
    expect(find.text('Ibim'), findsOneWidget);
    expect(find.text('Start your first lesson'), findsOneWidget);

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Alphabet · Lesson 1'), findsOneWidget);
    expect(audio.played, isNotEmpty, reason: 'autoplay pronounces the first card');

    final lesson = content.topics.first.lessons.first;
    for (var i = 0; i < lesson.itemIds.length; i++) {
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
    }
    expect(find.text('Lesson complete!'), findsOneWidget);
    expect(state.completedLessons, contains(lesson.id));
    expect(state.xp, AppState.xpPerLesson);

    await tester.tap(find.text('Check what you learned'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Question 1 of'), findsOneWidget);
  });

  testWidgets('every tab renders and search works', (tester) async {
    phoneSize(tester);
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance())..completeOnboarding(name: '', goal: 30);
    await tester.pumpWidget(KirikeniApp(state: state, content: content, audio: FakeAudio()));
    await tester.pumpAndSettle();

    for (final tab in ['Learn', 'Practice', 'Words', 'Profile', 'Home']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }

    await tester.tap(find.text('Words').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'crab');
    await tester.pumpAndSettle();
    expect(find.text('Crab'), findsWidgets);
  });
}
