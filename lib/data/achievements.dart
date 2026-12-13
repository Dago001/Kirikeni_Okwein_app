import 'package:flutter/material.dart';

import 'app_state.dart';

class Achievement {
  final String title;
  final String description;
  final IconData icon;
  final int target;
  final int Function(AppState s) value;
  const Achievement(this.title, this.description, this.icon, this.target, this.value);

  int current(AppState s) => value(s).clamp(0, target);
  bool unlocked(AppState s) => value(s) >= target;
}

int _bestStreak(AppState s) => s.bestStreak;

final achievements = <Achievement>[
  Achievement('First steps', 'Complete your first lesson', Icons.flag_rounded, 1, (s) => s.completedLessons.length),
  Achievement('Word collector', 'Learn 50 items', Icons.collections_bookmark_rounded, 50, (s) => s.learnedCount),
  Achievement('Vocabulary builder', 'Learn 250 items', Icons.auto_stories_rounded, 250, (s) => s.learnedCount),
  Achievement('Master listener', 'Master 100 items through review', Icons.hearing_rounded, 100, (s) => s.masteredCount),
  const Achievement('On fire', 'Reach a 3-day streak', Icons.local_fire_department_rounded, 3, _bestStreak),
  const Achievement('Committed', 'Reach a 7-day streak', Icons.whatshot_rounded, 7, _bestStreak),
  const Achievement('Unstoppable', 'Reach a 30-day streak', Icons.emoji_events_rounded, 30, _bestStreak),
  Achievement('Sharp ears', 'Score 100% on a quiz', Icons.verified_rounded, 1, (s) => s.perfectQuizzes),
  Achievement('Quiz champion', 'Answer 500 questions', Icons.military_tech_rounded, 500, (s) => s.answered),
  Achievement('Scholar', 'Earn 1000 XP', Icons.school_rounded, 1000, (s) => s.xp),
];
