import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';

/// Searchable list of every word, phrase and letter in the app.
class DictionaryTab extends StatefulWidget {
  const DictionaryTab({super.key});
  @override
  State<DictionaryTab> createState() => _DictionaryTabState();
}

class _DictionaryTabState extends State<DictionaryTab> {
  final _search = TextEditingController();
  String _query = '';
  String? _topicId;
  bool _favouritesOnly = false;
  bool _picturesOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<LearningItem> _results(ContentRepository content, AppState state) {
    Iterable<LearningItem> items = _query.isEmpty
        ? (content.allItems.toList()..sort((a, b) => a.english.toLowerCase().compareTo(b.english.toLowerCase())))
        : content.search(_query);
    if (_topicId != null) items = items.where((i) => i.topicId == _topicId);
    if (_favouritesOnly) items = items.where((i) => state.isFavourite(i.id));
    if (_picturesOnly) items = items.where((i) => i.hasImage);
    return items.toList();
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentRepository>();
    final state = context.watch<AppState>();
    final results = _results(content, state);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Words', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search ${content.itemCount} words and phrases',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () => setState(() {
                        _search.clear();
                        _query = '';
                      }),
                    ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
          FilterChip(
            label: const Text('Favourites'),
            avatar: const Icon(Icons.favorite_rounded, size: 16),
            selected: _favouritesOnly,
            onSelected: (v) => setState(() => _favouritesOnly = v),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('With pictures'),
            avatar: const Icon(Icons.image_rounded, size: 16),
            selected: _picturesOnly,
            onSelected: (v) => setState(() => _picturesOnly = v),
          ),
          const SizedBox(width: 8),
          for (final t in content.topics) ...[
            ChoiceChip(
              label: Text(t.title),
              selected: _topicId == t.id,
              onSelected: (v) => setState(() => _topicId = v ? t.id : null),
            ),
            const SizedBox(width: 8),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
        child: Text('${results.length} ${results.length == 1 ? 'result' : 'results'}',
            style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
      ),
      Expanded(
        child: results.isEmpty
            ? const EmptyState(icon: Icons.search_off_rounded, title: 'No matches', message: 'Try a different word or clear the filters.')
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: results.length,
                itemBuilder: (context, i) => ItemTile(results[i], showTopic: true),
              ),
      ),
    ]);
  }
}
