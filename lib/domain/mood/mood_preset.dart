import 'package:deep_sky/domain/mood/mood_emoji_utils.dart';
import 'package:material_ui/material_ui.dart';

/// Gender-neutral mood presets and custom mood constants for S3-4 (`F-04`, `SL-03`, `V-12`).
enum MoodPreset {
  peaceful(wireKey: 'peaceful', emoji: '🌸', tintColor: Color(0xFFF472B6)),
  cuddly(wireKey: 'cuddly', emoji: '🧸', tintColor: Color(0xFFFDA4AF)),
  lowEnergy(wireKey: 'low_energy', emoji: '☁️', tintColor: Color(0xFF93C5FD)),
  reflective(wireKey: 'reflective', emoji: '🌙', tintColor: Color(0xFFC4B5FD)),
  radiant(wireKey: 'radiant', emoji: '✨', tintColor: Color(0xFFFBBF24)),
  fragile(wireKey: 'fragile', emoji: '🍃', tintColor: Color(0xFF86EFAC));

  const MoodPreset({
    required this.wireKey,
    required this.emoji,
    required this.tintColor,
  });

  static const String customWireKey = 'custom';
  static const int maxCustomLabelLength = 12;
  static const Color customTintColor = Color(0xFFFFAFD3);
  static const List<String> customEmojiOptions = <String>[
    '✨',
    '💭',
    '☕',
    '🌷',
    '🦋',
    '🧸',
    '🍂',
    '💌',
    '🌸',
    '☁️',
    '🌙',
    '🍃',
    '💛',
    '🫶',
  ];

  final String wireKey;
  final String emoji;
  final Color tintColor;

  static MoodPreset? fromWireKey(String? key) {
    if (key == null) {
      return null;
    }
    for (final MoodPreset preset in MoodPreset.values) {
      if (preset.wireKey == key) {
        return preset;
      }
    }
    return null;
  }

  String localizedLabel(String languageCode) {
    final bool isIt = languageCode == 'it';
    return switch (this) {
      MoodPreset.peaceful => isIt ? 'In pace' : 'Peaceful',
      MoodPreset.cuddly => isIt ? 'Voglia di coccole' : 'Cuddly',
      MoodPreset.lowEnergy => isIt ? 'Senza energie' : 'Low energy',
      MoodPreset.reflective => isIt ? 'Tra i pensieri' : 'Reflective',
      MoodPreset.radiant => isIt ? 'Luce dentro' : 'Radiant',
      MoodPreset.fragile => isIt ? "Un po' fragile" : 'A bit fragile',
    };
  }

  String localizedSubtitle(String languageCode) {
    final bool isIt = languageCode == 'it';
    return switch (this) {
      MoodPreset.peaceful =>
        isIt ? 'Cuore leggero e tranquillo' : 'Light and quiet heart',
      MoodPreset.cuddly =>
        isIt ? 'Abbracci e vicinanza' : 'Craving hugs and closeness',
      MoodPreset.lowEnergy => isIt ? 'Giornata faticosa' : 'A draining day',
      MoodPreset.reflective =>
        isIt
            ? 'Pensieri intimi tra le stelle'
            : 'Quiet thoughts under the stars',
      MoodPreset.radiant =>
        isIt ? 'Un sorriso da condividere' : 'A smile to share',
      MoodPreset.fragile =>
        isIt ? 'Serve un tocco delicato' : 'Needing a gentle touch',
    };
  }

  String localizedEmojiSemantics(String languageCode) {
    final bool isIt = languageCode == 'it';
    return switch (this) {
      MoodPreset.peaceful => isIt ? 'Fiore di ciliegio' : 'Cherry blossom',
      MoodPreset.cuddly => isIt ? 'Orsacchiotto' : 'Teddy bear',
      MoodPreset.lowEnergy => isIt ? 'Nuvola' : 'Cloud',
      MoodPreset.reflective => isIt ? 'Luna crescente' : 'Crescent moon',
      MoodPreset.radiant => isIt ? 'Scintille' : 'Sparkles',
      MoodPreset.fragile =>
        isIt ? 'Foglia al vento' : 'Leaf fluttering in wind',
    };
  }

  /// Strips emojis, trims [raw], and clamps it to at most [maxCustomLabelLength]
  /// grapheme clusters.
  static String clampCustomLabel(String raw) {
    final String withoutEmojis = MoodEmojiUtils.stripEmojis(raw);
    final String trimmed = withoutEmojis.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    return trimmed.characters.take(maxCustomLabelLength).toString();
  }

  /// Extracts a single valid emoji grapheme from [raw], falling back to the default option.
  static String normalizeCustomEmoji(String? raw) {
    final String? extracted = MoodEmojiUtils.extractSingleEmoji(raw ?? '');
    return extracted ?? customEmojiOptions.first;
  }
}
