import 'package:flutter/services.dart';

import '../../core/models/composition.dart';
import '../explore/data/demo_feed.dart';

/// Longest display name, in characters.
const int kDisplayNameMaxLength = 30;

/// Longest handle, counting the leading "@".
const int kHandleMaxLength = 20;

/// Longest bio, in characters.
const int kBioMaxLength = 160;

/// Avatar emoji offered when editing the profile. All of them date from
/// 2016 or earlier, so older Android versions can draw every one.
const List<String> kAvatarEmojis = [
  '🎹', '🎵', '🎶', '🎼', '🎸', '🎻', '🎺', '🎷', //
  '🥁', '🎤', '🎧', '📻', '🌙', '🌅', '🌊', '🌿', //
  '☕', '🔥', '⭐', '💜', '🦊', '🐱', '🦉', '🐝', //
];

/// An avatar background colour and the name a screen reader says for it.
class AvatarColor {
  const AvatarColor(this.value, this.name);

  /// ARGB value, as stored in settings.
  final int value;
  final String name;
}

/// Avatar colours offered when editing the profile.
const List<AvatarColor> kAvatarColors = [
  AvatarColor(0xFF6C63FF, 'Violet'),
  AvatarColor(0xFFFF6584, 'Coral'),
  AvatarColor(0xFFE17055, 'Terracotta'),
  AvatarColor(0xFFFDCB6E, 'Amber'),
  AvatarColor(0xFF00B894, 'Green'),
  AvatarColor(0xFF4ECDC4, 'Teal'),
  AvatarColor(0xFF74B9FF, 'Sky blue'),
  AvatarColor(0xFFA29BFE, 'Lavender'),
  AvatarColor(0xFFE84393, 'Pink'),
  AvatarColor(0xFF8395A7, 'Slate'),
];

/// The part of a handle after "@", cleaned up: upper-case ASCII letters
/// become lower case, and anything other than a-z, 0-9, dot and underscore
/// is dropped. Cut to fit [kHandleMaxLength] with the "@" added back.
String sanitizeHandleBody(String raw) {
  final out = StringBuffer();
  for (final unit in raw.codeUnits) {
    if (out.length >= kHandleMaxLength - 1) break;
    final isUpper = unit >= 0x41 && unit <= 0x5A;
    final lower = isUpper ? unit + 0x20 : unit;
    final isLetter = lower >= 0x61 && lower <= 0x7A;
    final isDigit = lower >= 0x30 && lower <= 0x39;
    if (isLetter || isDigit || lower == 0x2E || lower == 0x5F) {
      out.writeCharCode(lower);
    }
  }
  return out.toString();
}

/// Turns anything typed into a well-formed handle: "@" followed by
/// [sanitizeHandleBody]. Returns just "@" when nothing usable was typed.
String normalizeHandle(String raw) => '@${sanitizeHandleBody(raw)}';

/// Why [name] can't be saved as a display name, or null if it can.
String? validateDisplayName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return 'Enter a name';
  if (trimmed.length > kDisplayNameMaxLength) {
    return 'Use $kDisplayNameMaxLength characters or fewer';
  }
  return null;
}

/// Why [handle] (with its "@") can't be saved, or null if it can.
String? validateHandle(String handle) {
  if (handle != normalizeHandle(handle)) {
    return 'Use lower-case letters, digits, dots and underscores';
  }
  if (handle.length < 2) return 'Enter a handle';
  if (demoAuthorByHandle(handle) != null) return 'That handle belongs to a demo profile';
  return null;
}

/// Finds the demo author a profile link points at. Accepts the handle as
/// written ("@sarah.composes"), still percent-encoded from a URL, or
/// without its "@". Returns null when nobody matches.
DemoAuthor? resolveDemoAuthor(String handle) {
  var decoded = handle;
  try {
    decoded = Uri.decodeComponent(handle);
  } on ArgumentError {
    // Not percent-encoded after all; use it as given.
  }
  for (final candidate in {handle, decoded, '@$handle', '@$decoded'}) {
    final author = demoAuthorByHandle(candidate.trim());
    if (author != null) return author;
  }
  return null;
}

/// Keeps a handle field's text valid as it is typed or pasted. The field
/// holds only the part after "@".
class HandleInputFormatter extends TextInputFormatter {
  const HandleInputFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = sanitizeHandleBody(newValue.text);
    if (text == newValue.text) return newValue;
    final end = newValue.selection.end.clamp(0, newValue.text.length);
    final caret = sanitizeHandleBody(newValue.text.substring(0, end)).length;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret.clamp(0, text.length)),
    );
  }
}

/// The numbers shown on the user's own profile.
class ProfileCounts {
  const ProfileCounts({required this.compositions, required this.published, required this.notes});

  /// Counts over the whole library: every composition, how many are
  /// published, and all their notes added up.
  factory ProfileCounts.of(Iterable<Composition> library) {
    var compositions = 0, published = 0, notes = 0;
    for (final c in library) {
      compositions++;
      if (c.status == CompositionStatus.published) published++;
      notes += c.notes.length;
    }
    return ProfileCounts(compositions: compositions, published: published, notes: notes);
  }

  final int compositions;
  final int published;
  final int notes;
}
