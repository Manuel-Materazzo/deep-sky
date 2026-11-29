import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Unicode emoji detection and input formatters for S3-4 (`F-04`, `S4-D01`).
class MoodEmojiUtils {
  const MoodEmojiUtils._();

  /// Returns true when [grapheme] represents an emoji cluster rather than plain text.
  ///
  /// Preserves ASCII/Latin letters, Italian accented letters, digits without keycaps,
  /// spaces, apostrophes, hyphens, and standard punctuation as non-emoji.
  static bool isEmojiGrapheme(String grapheme) {
    if (grapheme.isEmpty) {
      return false;
    }
    for (final int rune in grapheme.runes) {
      if (rune == 0xFE0F || rune == 0x20E3 || rune == 0x200D) {
        return true;
      }
      if (rune >= 0x1F000 && rune <= 0x1FAFF) {
        return true;
      }
      if (rune >= 0x2600 && rune <= 0x27BF) {
        return true;
      }
      if (_isTechnicalOrSymbolEmojiRune(rune)) {
        return true;
      }
    }
    return false;
  }

  static bool _isTechnicalOrSymbolEmojiRune(int rune) {
    return (rune >= 0x231A && rune <= 0x231B) ||
        rune == 0x2328 ||
        rune == 0x23CF ||
        (rune >= 0x23E9 && rune <= 0x23F3) ||
        (rune >= 0x23F8 && rune <= 0x23FA) ||
        (rune >= 0x25AA && rune <= 0x25AB) ||
        rune == 0x25B6 ||
        rune == 0x25C0 ||
        (rune >= 0x25FB && rune <= 0x25FE) ||
        (rune >= 0x2B05 && rune <= 0x2B07) ||
        (rune >= 0x2B1B && rune <= 0x2B1C) ||
        rune == 0x2B50 ||
        rune == 0x2B55 ||
        rune == 0x203C ||
        rune == 0x2049 ||
        rune == 0x2139 ||
        (rune >= 0x2194 && rune <= 0x21AA) ||
        (rune >= 0x2934 && rune <= 0x2935) ||
        rune == 0x3030 ||
        rune == 0x303D ||
        rune == 0x3297 ||
        rune == 0x3299;
  }

  /// Removes all emoji grapheme clusters from [input], keeping plain text intact.
  static String stripEmojis(String input) {
    if (input.isEmpty) {
      return input;
    }
    final StringBuffer buffer = StringBuffer();
    for (final String grapheme in input.characters) {
      if (!isEmojiGrapheme(grapheme)) {
        buffer.write(grapheme);
      }
    }
    return buffer.toString();
  }

  /// Extracts every emoji grapheme cluster from [input] in order.
  static List<String> extractEmojis(String input) {
    if (input.isEmpty) {
      return const <String>[];
    }
    final List<String> emojis = <String>[];
    for (final String grapheme in input.characters) {
      if (isEmojiGrapheme(grapheme)) {
        emojis.add(grapheme);
      }
    }
    return emojis;
  }

  /// Returns the first emoji grapheme cluster in [input], or `null` if none exists.
  static String? extractSingleEmoji(String input) {
    for (final String grapheme in input.characters) {
      if (isEmojiGrapheme(grapheme)) {
        return grapheme;
      }
    }
    return null;
  }
}

/// Strips any emoji graphemes typed or pasted into the custom mood label field.
class NoEmojiTextInputFormatter extends TextInputFormatter {
  const NoEmojiTextInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String sanitized = MoodEmojiUtils.stripEmojis(newValue.text);
    if (sanitized == newValue.text) {
      return newValue;
    }
    final int rawOffset = newValue.selection.baseOffset;
    if (rawOffset < 0) {
      return TextEditingValue(
        text: sanitized,
        selection: const TextSelection.collapsed(offset: -1),
        composing: TextRange.empty,
      );
    }
    final String rawPrefix = newValue.text.substring(
      0,
      rawOffset.clamp(0, newValue.text.length),
    );
    final int nextOffset = MoodEmojiUtils.stripEmojis(rawPrefix).length
        .clamp(0, sanitized.length);
    return TextEditingValue(
      text: sanitized,
      selection: TextSelection.collapsed(offset: nextOffset),
      composing: TextRange.empty,
    );
  }
}

/// Accepts at most one emoji grapheme from the native keyboard (replacing any prior emoji)
/// and rejects plain text/digits while allowing empty deletion.
class SingleEmojiTextInputFormatter extends TextInputFormatter {
  const SingleEmojiTextInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }
    final List<String> newEmojis = MoodEmojiUtils.extractEmojis(newValue.text);
    if (newEmojis.isEmpty) {
      return oldValue;
    }
    final String chosen;
    if (newEmojis.length == 1) {
      chosen = newEmojis.first;
    } else {
      final List<String> oldEmojis = MoodEmojiUtils.extractEmojis(
        oldValue.text,
      );
      final String? previous = oldEmojis.isNotEmpty ? oldEmojis.first : null;
      chosen = newEmojis.lastWhere(
        (String emoji) => emoji != previous,
        orElse: () => newEmojis.last,
      );
    }
    return TextEditingValue(
      text: chosen,
      selection: TextSelection.collapsed(offset: chosen.length),
      composing: TextRange.empty,
    );
  }
}
