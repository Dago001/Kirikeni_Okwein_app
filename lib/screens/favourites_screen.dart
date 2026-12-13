import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';
import 'flows.dart';

class FavouritesScreen extends StatelessWidget {
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = context.watch<ContentRepository>().itemsFor(state.favourites);
    return Scaffold(
      appBar: AppBar(title: const Text('Favourites')),
      body: items.isEmpty
          ? const EmptyState(
              icon: Icons.favorite_border_rounded,
              title: 'No favourites yet',
              message: 'Tap the heart on a flashcard or in the word list to save words you want to keep practising.',
            )
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => openQuiz(context, title: 'Favourites quiz', targets: items, count: items.length.clamp(1, 15)),
                    icon: const Icon(Icons.quiz_rounded),
                    label: const Text('Quiz'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openRepeat(context, 'Favourites', items),
                    icon: const Icon(Icons.record_voice_over_rounded),
                    label: const Text('Repeat'),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              for (final item in items) ItemTile(item, showTopic: true),
            ]),
    );
  }
}
