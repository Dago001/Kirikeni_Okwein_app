import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/content_repository.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentRepository>();
    final items = content.allItems;
    final pictures = items.where((i) => i.hasImage).length;
    final sentences = items.fold<int>(0, (n, i) => n + i.sentences.length);
    final verified = items.where((i) => i.hasKirikeni).length;
    final lessons = content.topics.fold<int>(0, (n, t) => n + t.lessons.length);

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
          child: Image.asset('assets/images/logo_wakirike.png', height: 100),
        ),
        const SizedBox(height: 24),
        Text('Kirikeni Okwèin 2.0', style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        const Text(
          'Kirikeni Okwèin helps children, families and the diaspora learn the Wakirike (Okrika) language. '
          'Every word in the app is spoken by a native speaker, so you learn the true sounds and tones.',
        ),
        const SizedBox(height: 8),
        Text('…ama ibi gose', style: TextStyle(color: context.colors.secondary, fontStyle: FontStyle.italic, fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 20),
        Card(
          child: Column(children: [
            _row(context, Icons.record_voice_over_rounded, 'Native recordings', '${items.length + sentences}'),
            _row(context, Icons.category_rounded, 'Topics', '${content.topics.length}'),
            _row(context, Icons.menu_book_rounded, 'Lessons', '$lessons'),
            _row(context, Icons.image_rounded, 'Illustrated words', '$pictures'),
            _row(context, Icons.chat_rounded, 'Example sentences', '$sentences'),
            _row(context, Icons.spellcheck_rounded, 'Verified Kirikeni spellings', '$verified'),
          ]),
        ),
        const SizedBox(height: 20),
        Card(
          color: context.colors.secondaryContainer.withValues(alpha: .5),
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'About spellings: the recordings are the reference for every word. Written Kirikeni spellings are '
              'added only after review by native speakers, so some words show "Listen for the Kirikeni" until '
              'their spelling has been verified.',
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Built with the Wakirike Development Coalition. Content from Kirikeni Okwèin v1.2.',
            style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
      ]),
    );
  }

  Widget _row(BuildContext context, IconData icon, String label, String value) => ListTile(
        leading: Icon(icon, color: context.colors.primary),
        title: Text(label),
        trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      );
}
