import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kirikeni_okwein/data/app_state.dart';
import 'package:kirikeni_okwein/data/content_repository.dart';
import 'package:kirikeni_okwein/main.dart';
import 'package:kirikeni_okwein/models/subscription.dart';
import 'package:kirikeni_okwein/services/audio_service.dart';

ContentRepository _sampleContent() => ContentRepository.fromJson({
      'groups': [
        {'id': 'foundations', 'title': 'Foundations'},
      ],
      'topics': [
        {
          'id': 'alphabet',
          'title': 'Alphabet',
          'subtitle': 'Letters and sounds',
          'group': 'foundations',
          'icon': '',
          'color': 'FF5B3FD9',
          'lessons': [
            {'id': 'alphabet_1', 'title': 'Lesson 1', 'items': ['a']},
            {'id': 'alphabet_2', 'title': 'Lesson 2', 'items': ['b']},
          ],
        },
        {
          'id': 'greetings',
          'title': 'Greetings',
          'subtitle': 'Daily greetings',
          'group': 'foundations',
          'icon': '',
          'color': 'FFFF9800',
          'lessons': [
            {'id': 'greetings_1', 'title': 'Lesson 1', 'items': ['a']},
          ],
        },
      ],
      'items': [
        {'id': 'a', 'topic': 'alphabet', 'type': 'letter', 'english': 'A', 'kirikeni': 'A', 'audio': 'assets/audio/a.mp3'},
        {'id': 'b', 'topic': 'alphabet', 'type': 'letter', 'english': 'B', 'kirikeni': 'B', 'audio': 'assets/audio/b.mp3'},
      ],
      'sounds': {},
      'videos': [
        {'id': 'yt123', 'title': 'Lesson 1 Video', 'topic': 'alphabet'},
      ],
    });

void main() {
  test('Lesson 1 is free while Lesson 2+ requires an active subscription', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = AppState(prefs);
    final content = _sampleContent();

    final l1 = content.lesson('alphabet_1')!;
    final l2 = content.lesson('alphabet_2')!;
    final g1 = content.lesson('greetings_1')!;

    // Only the Introduction lesson (Alphabet · Lesson 1) is free for guests.
    expect(state.isLessonFree(l1), isTrue);
    expect(state.canAccessLesson(l1), isTrue);
    expect(state.isLessonFree(l2), isFalse);
    expect(state.canAccessLesson(l2), isFalse);
    expect(state.isLessonFree(g1), isFalse);
    expect(state.canAccessLesson(g1), isFalse);

    // Activate annual subscription -> unlocks all lessons
    state.setSubscription(SubscriptionStatus(
      plan: SubscriptionPlan.annual,
      active: true,
      expiresAt: DateTime.now().add(const Duration(days: 365)),
      provider: 'paystack',
      willRenew: false,
    ));
    expect(state.isSubscribed, isTrue);
    expect(state.canAccessLesson(l2), isTrue);
    expect(state.canAccessLesson(g1), isTrue);

    // Persists offline across restarts
    final reloaded = AppState(prefs);
    expect(reloaded.isSubscribed, isTrue);
    expect(reloaded.subscription.plan, SubscriptionPlan.annual);
    expect(reloaded.subscription.provider, 'paystack');

    // Expired subscription re-locks Lesson 2 without erasing completed progress
    reloaded.completeLesson(l1.id, l1.itemIds);
    reloaded.setSubscription(SubscriptionStatus(
      plan: SubscriptionPlan.monthly,
      active: true,
      expiresAt: DateTime.now().subtract(const Duration(days: 1)),
      provider: 'stripe',
    ));
    expect(reloaded.isSubscribed, isFalse);
    expect(reloaded.canAccessLesson(l2), isFalse);
    expect(reloaded.completedLessons.contains(l1.id), isTrue);

    // Account isolation: switching accounts or logging out clears another user's cached plan
    reloaded.setActiveAccountUid('uid_paid_user');
    reloaded.setSubscription(SubscriptionStatus(
      plan: SubscriptionPlan.annual,
      active: true,
      expiresAt: DateTime.now().add(const Duration(days: 365)),
      provider: 'paystack',
      ownerUid: 'uid_paid_user',
    ));
    expect(reloaded.isSubscribed, isTrue);

    reloaded.setActiveAccountUid('uid_unpaid_user');
    expect(reloaded.isSubscribed, isFalse);
    expect(reloaded.canAccessLesson(l2), isFalse);

    reloaded.setActiveAccountUid(null);
    expect(reloaded.isSubscribed, isFalse);
  });

  test('ContentRepository merges remote CMS topics, lessons, items, and uploaded videos', () {
    final content = _sampleContent();
    expect(content.topic('alphabet')!.lessons.length, 2);
    expect(content.videos.length, 1);

    content.mergeRemoteContent({
      'topics': [
        {
          'id': 'songs',
          'title': 'Traditional Songs',
          'subtitle': 'Wakirike folk songs',
          'group': 'foundations',
          'color': 'FF1E88E5',
          'icon': 'http://localhost:8787/uploads/image/songs.jpg',
        },
      ],
      'items': [
        {
          'id': 'cms_word_1',
          'topic': 'alphabet',
          'type': 'phrase',
          'english': 'Peace to the town',
          'kirikeni': 'Ama ibi gose',
          'audio': 'http://localhost:8787/uploads/audio/ibi_gose.mp3',
          'image': 'http://localhost:8787/uploads/image/town.jpg',
        },
      ],
      'lessons': [
        {
          'id': 'alphabet_cms_1',
          'topicId': 'alphabet',
          'title': 'Lesson 3: Bonus Sounds',
          'items': ['cms_word_1'],
        },
      ],
      'videos': [
        {
          'id': 'vid_upload_1',
          'title': 'Lesson 15: Uploaded Video',
          'topic': 'alphabet',
          'videoUrl': 'http://localhost:8787/uploads/video/lesson15.mp4',
          'isUploaded': true,
        },
      ],
    });

    expect(content.topic('songs')?.title, 'Traditional Songs');
    expect(content.topic('alphabet')!.lessons.length, 3);
    expect(content.lesson('alphabet_cms_1')?.title, 'Lesson 3: Bonus Sounds');
    expect(content.item('cms_word_1')?.kirikeni, 'Ama ibi gose');
    expect(content.videos.length, 2);
    expect(content.videos.first.isUploaded, isTrue);
    expect(content.videos.first.url.toString(), 'http://localhost:8787/uploads/video/lesson15.mp4');
  });

  testWidgets('Onboarding shows returning-user Sign in button for device recovery', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = AppState(prefs);
    final content = _sampleContent();

    await tester.pumpWidget(KirikeniApp(state: state, content: content, audio: AudioService()));
    await tester.pumpAndSettle();

    expect(find.text('Already have an account? Sign in'), findsOneWidget);
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });
}
