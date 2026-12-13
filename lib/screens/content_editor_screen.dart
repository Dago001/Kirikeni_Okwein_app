import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../services/cloud.dart';
import '../services/content_editor.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';
import 'backup_screen.dart';

enum _Filter { missing, edited, all }

/// Lets native speakers correct labels and add verified Kirikeni spellings inside the app.
class ContentEditorScreen extends StatefulWidget {
  const ContentEditorScreen({super.key});
  @override
  State<ContentEditorScreen> createState() => _ContentEditorScreenState();
}

class _ContentEditorScreenState extends State<ContentEditorScreen> {
  _Filter _filter = _Filter.missing;
  String? _topicId;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final editor = context.watch<ContentEditor>();
    final content = context.watch<ContentRepository>();
    final edited = editor.effective;
    var items = [for (final t in content.topics) ...content.topicItems(t.id)];
    if (_topicId != null) items = items.where((i) => i.topicId == _topicId).toList();
    items = switch (_filter) {
      _Filter.missing => items.where((i) => !i.hasKirikeni).toList(),
      _Filter.edited => items.where((i) => edited.containsKey(i.id)).toList(),
      _Filter.all => items,
    };
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      items = items.where((i) => i.english.toLowerCase().contains(q) || i.kirikeni.toLowerCase().contains(q) || i.id.contains(q)).toList();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Content editor'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => switch (v) {
              'export' => _export(context),
              'import' => _import(context),
              'publish' => _publish(context),
              'discard' => _discard(context),
              _ => null,
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'export', child: Text('Copy edits as CSV')),
              const PopupMenuItem(value: 'import', child: Text('Import CSV')),
              if (editor.isEditor && editor.local.isNotEmpty)
                PopupMenuItem(value: 'publish', child: Text('Publish ${editor.local.length} saved edits')),
              if (editor.local.isNotEmpty) const PopupMenuItem(value: 'discard', child: Text('Discard edits on this device')),
            ],
          ),
        ],
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _StatusCard(editor: editor, total: content.itemCount),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(hintText: 'Search by English, Kirikeni or ID', prefixIcon: Icon(Icons.search_rounded)),
            ),
          ]),
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final f in _Filter.values) ...[
              ChoiceChip(
                label: Text(switch (f) {
                  _Filter.missing => 'Needs spelling',
                  _Filter.edited => 'Edited (${edited.length})',
                  _Filter.all => 'All',
                }),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
              const SizedBox(width: 8),
            ],
            const VerticalDivider(width: 16),
            DropdownButton<String?>(
              value: _topicId,
              hint: const Text('All topics'),
              underline: const SizedBox(),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('All topics')),
                for (final t in content.topics) DropdownMenuItem<String?>(value: t.id, child: Text(t.title)),
              ],
              onChanged: (v) => setState(() => _topicId = v),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text('${items.length} items', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
        ),
        Expanded(
          child: items.isEmpty
              ? const EmptyState(icon: Icons.task_alt_rounded, title: 'Nothing here', message: 'No items match this filter.')
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: items.length,
                  itemBuilder: (context, i) => _EditorTile(item: items[i], edited: edited.containsKey(items[i].id), pending: editor.local.containsKey(items[i].id)),
                ),
        ),
      ]),
    );
  }

  Future<void> _export(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: context.read<ContentEditor>().exportCsv()));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('CSV copied. Paste it into tools/translations.csv to build it into the next release.'),
      ));
    }
  }

  Future<void> _import(BuildContext context) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import CSV'),
        content: TextField(
          controller: controller,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(hintText: 'Paste CSV with columns id, kirikeni, english_override, note, reviewed_by'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Import')),
        ],
      ),
    );
    controller.dispose();
    if (text == null || !context.mounted) return;
    final n = context.read<ContentEditor>().importCsv(text);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n == 0 ? 'No changes found in that CSV.' : 'Imported $n edits.')));
  }

  Future<void> _publish(BuildContext context) async {
    final n = await context.read<ContentEditor>().publishLocal();
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Published $n edits to all users.')));
  }

  Future<void> _discard(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard edits on this device?'),
        content: const Text('Edits that have not been published or exported will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) context.read<ContentEditor>().discardLocal();
  }
}

class _StatusCard extends StatelessWidget {
  final ContentEditor editor;
  final int total;
  const _StatusCard({required this.editor, required this.total});

  @override
  Widget build(BuildContext context) {
    final verified = editor.verifiedSpellings;
    final (icon, color, text) = editor.isEditor
        ? (Icons.public_rounded, AppTheme.success, 'Signed in as an approved editor. Your edits publish to every learner.')
        : Cloud.ready && editor.editorEmail == null
            ? (Icons.phone_android_rounded, AppTheme.amber, 'Edits are saved on this device. Approved editors sign in under Backup & sync to publish to everyone.')
            : (Icons.phone_android_rounded, AppTheme.amber, 'Edits are saved on this device. Use "Copy edits as CSV" to send them to the app team.');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('$verified of $total spellings added',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            Text('${(verified / total * 100).toStringAsFixed(0)}%', style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: verified / total, minHeight: 6, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant))),
          ]),
          if (Cloud.ready && !editor.isEditor && editor.editorEmail == null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupScreen())),
                child: const Text('Sign in'),
              ),
            ),
        ]),
      ),
    );
  }
}

class _EditorTile extends StatelessWidget {
  final LearningItem item;
  final bool edited;
  final bool pending;
  const _EditorTile({required this.item, required this.edited, required this.pending});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          onTap: () => showItemEditor(context, item),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              ItemThumb(item, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.english, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(item.hasKirikeni ? item.kirikeni : 'No spelling yet',
                      style: TextStyle(
                        color: item.hasKirikeni ? context.colors.secondary : context.colors.onSurfaceVariant,
                        fontStyle: item.hasKirikeni ? FontStyle.normal : FontStyle.italic,
                        fontWeight: item.hasKirikeni ? FontWeight.w700 : FontWeight.normal,
                      )),
                ]),
              ),
              if (edited)
                Tooltip(
                  message: pending ? 'Saved on this device' : 'Published',
                  child: Icon(pending ? Icons.edit_note_rounded : Icons.cloud_done_rounded,
                      size: 20, color: pending ? AppTheme.amber : AppTheme.success),
                ),
              const SizedBox(width: 6),
              AudioButton(item.audio, size: 38),
            ]),
          ),
        ),
      );
}

Future<void> showItemEditor(BuildContext context, LearningItem item) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => ItemEditSheet(item: item),
    );

/// Edit form for one item. Special Wakirike letters and tone marks are one tap away.
class ItemEditSheet extends StatefulWidget {
  final LearningItem item;
  const ItemEditSheet({super.key, required this.item});
  @override
  State<ItemEditSheet> createState() => _ItemEditSheetState();
}

class _ItemEditSheetState extends State<ItemEditSheet> {
  late final _english = TextEditingController(text: widget.item.english);
  late final _kirikeni = TextEditingController(text: widget.item.kirikeni);
  late final _note = TextEditingController(text: widget.item.note);
  late final _reviewer = TextEditingController(text: context.read<ContentEditor>().effective[widget.item.id]?.reviewedBy ?? '');
  bool _saving = false;

  // Letters from the Wakirike alphabet, plus combining tone marks (acute = high,
  // grave = low, circumflex = falling) that attach to the previous letter.
  static const _letters = ['ḅ', 'ḍ', 'ẹ', 'ị', 'ñ', 'ọ', 'ụ', 'Ḅ', 'Ḍ', 'Ẹ', 'Ị', 'Ñ', 'Ọ', 'Ụ'];
  static const _tones = [('́', 'high  ́'), ('̀', 'low  ̀'), ('̂', 'falling  ̂')];

  @override
  void dispose() {
    _english.dispose();
    _kirikeni.dispose();
    _note.dispose();
    _reviewer.dispose();
    super.dispose();
  }

  void _insert(String text) {
    final sel = _kirikeni.selection;
    final value = _kirikeni.text;
    final start = sel.isValid ? sel.start : value.length;
    final end = sel.isValid ? sel.end : value.length;
    _kirikeni.value = TextEditingValue(
      text: value.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final published = await context.read<ContentEditor>().save(
          widget.item.id,
          english: _english.text,
          kirikeni: _kirikeni.text,
          note: _note.text,
          reviewedBy: _reviewer.text,
        );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(published ? 'Saved and published to all learners.' : 'Saved on this device.')));
  }

  @override
  Widget build(BuildContext context) {
    final original = context.read<ContentRepository>().original(widget.item.id);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
        Row(children: [
          ItemThumb(widget.item, size: 56),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Edit item', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text('ID: ${widget.item.id}', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
            ]),
          ),
          AudioButton(widget.item.audio, size: 48),
        ]),
        const SizedBox(height: 16),
        TextField(controller: _english, decoration: const InputDecoration(labelText: 'English meaning')),
        if (original != null && original.english != _english.text)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text('Originally: ${original.english}', style: TextStyle(fontSize: 12, color: context.colors.onSurfaceVariant)),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _kirikeni,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(labelText: 'Kirikeni spelling', helperText: 'Only add spellings checked by a native speaker.'),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final l in _letters) ActionChip(label: Text(l, style: const TextStyle(fontSize: 16)), onPressed: () => _insert(l)),
          for (final (mark, label) in _tones) ActionChip(label: Text(label), onPressed: () => _insert(mark)),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _note, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'Usage, other meanings…')),
        const SizedBox(height: 12),
        TextField(controller: _reviewer, decoration: const InputDecoration(labelText: 'Checked by (optional)', hintText: 'Name of the native speaker who checked it')),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_rounded),
          label: const Text('Save'),
        ),
      ]),
    );
  }
}
