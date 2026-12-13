import 'package:flutter/material.dart';

enum ItemType { letter, number, word, phrase, sentence }

/// One learnable thing: a letter, word, phrase or sentence with its native recording.
class LearningItem {
  final String id;
  final String topicId;
  final ItemType type;
  final String english;

  /// Verified Kirikeni spelling. Empty until filled from reviewed sources
  /// (tools/translations.csv) — never guessed.
  final String kirikeni;
  final String audio;
  final List<String> sentences;
  final List<String> altAudio;
  final String image;
  final String? glyph;

  /// Optional note from content editors (usage, alternative meanings…).
  final String note;

  const LearningItem({
    required this.id,
    required this.topicId,
    required this.type,
    required this.english,
    required this.kirikeni,
    required this.audio,
    required this.sentences,
    required this.altAudio,
    required this.image,
    this.glyph,
    this.note = '',
  });

  bool get hasImage => image.isNotEmpty;
  bool get hasKirikeni => kirikeni.isNotEmpty;

  LearningItem withOverride(ItemOverride o) => LearningItem(
        id: id,
        topicId: topicId,
        type: type,
        english: o.english?.isNotEmpty == true ? o.english! : english,
        kirikeni: o.kirikeni ?? kirikeni,
        audio: audio,
        sentences: sentences,
        altAudio: altAudio,
        image: image,
        glyph: glyph,
        note: o.note ?? note,
      );

  factory LearningItem.fromJson(Map<String, dynamic> j) => LearningItem(
        id: j['id'] as String,
        topicId: j['topic'] as String,
        type: ItemType.values.byName(j['type'] as String),
        english: j['english'] as String,
        kirikeni: (j['kirikeni'] as String?) ?? '',
        audio: j['audio'] as String,
        sentences: List<String>.from(j['sentences'] as List? ?? const []),
        altAudio: List<String>.from(j['altAudio'] as List? ?? const []),
        image: (j['image'] as String?) ?? '',
        glyph: j['glyph'] as String?,
        note: (j['note'] as String?) ?? '',
      );
}

/// An editor's correction to one item. Null fields leave the bundled value unchanged.
class ItemOverride {
  final String? english;
  final String? kirikeni;
  final String? note;
  final String? reviewedBy;

  /// Milliseconds since the epoch; the newest edit wins when merging.
  final int updatedAt;
  final String? editor;

  const ItemOverride({this.english, this.kirikeni, this.note, this.reviewedBy, required this.updatedAt, this.editor});

  Map<String, dynamic> toJson() => {
        if (english != null) 'english': english,
        if (kirikeni != null) 'kirikeni': kirikeni,
        if (note != null) 'note': note,
        if (reviewedBy != null) 'reviewedBy': reviewedBy,
        'updatedAt': updatedAt,
        if (editor != null) 'editor': editor,
      };

  factory ItemOverride.fromJson(Map<String, dynamic> j) => ItemOverride(
        english: j['english'] as String?,
        kirikeni: j['kirikeni'] as String?,
        note: j['note'] as String?,
        reviewedBy: j['reviewedBy'] as String?,
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        editor: j['editor'] as String?,
      );
}

/// A video lesson — either from the WDC YouTube course or directly uploaded via the Admin CMS.
class VideoLesson {
  final String id;
  final String title;
  final String? topicId;
  final String? videoUrl;
  final String? thumbnailUrl;
  final String description;
  final bool isUploaded;

  const VideoLesson({
    required this.id,
    required this.title,
    this.topicId,
    this.videoUrl,
    this.thumbnailUrl,
    this.description = '',
    this.isUploaded = false,
  });

  Uri get url => videoUrl != null && videoUrl!.isNotEmpty
      ? Uri.parse(videoUrl!)
      : Uri.parse('https://www.youtube.com/watch?v=$id');

  String get thumbnail => thumbnailUrl != null && thumbnailUrl!.isNotEmpty
      ? thumbnailUrl!
      : isUploaded
          ? ''
          : 'https://img.youtube.com/vi/$id/hqdefault.jpg';

  factory VideoLesson.fromJson(Map<String, dynamic> j) => VideoLesson(
        id: j['id'] as String,
        title: j['title'] as String,
        topicId: j['topic'] as String?,
        videoUrl: j['videoUrl'] as String?,
        thumbnailUrl: j['thumbnail'] as String?,
        description: (j['description'] as String?) ?? '',
        isUploaded: j['isUploaded'] as bool? ?? (j['videoUrl'] != null && (j['videoUrl'] as String).isNotEmpty),
      );
}

class Lesson {
  final String id;
  final String topicId;
  final String title;
  final int index;
  final List<String> itemIds;
  const Lesson({required this.id, required this.topicId, required this.title, required this.index, required this.itemIds});
}

class Topic {
  final String id;
  final String title;
  final String subtitle;
  final String groupId;
  final String icon;
  final Color color;
  final List<Lesson> lessons;
  const Topic({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.groupId,
    required this.icon,
    required this.color,
    required this.lessons,
  });

  List<String> get itemIds => [for (final l in lessons) ...l.itemIds];
  int get itemCount => lessons.fold(0, (n, l) => n + l.itemIds.length);

  factory Topic.fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String;
    final lessons = <Lesson>[];
    final raw = j['lessons'] as List;
    for (var i = 0; i < raw.length; i++) {
      final l = raw[i] as Map<String, dynamic>;
      lessons.add(Lesson(
        id: l['id'] as String,
        topicId: id,
        title: l['title'] as String,
        index: i,
        itemIds: List<String>.from(l['items'] as List),
      ));
    }
    return Topic(
      id: id,
      title: j['title'] as String,
      subtitle: j['subtitle'] as String,
      groupId: j['group'] as String,
      icon: j['icon'] as String,
      color: Color(int.parse(j['color'] as String, radix: 16)),
      lessons: lessons,
    );
  }
}

class TopicGroup {
  final String id;
  final String title;
  const TopicGroup(this.id, this.title);
}
