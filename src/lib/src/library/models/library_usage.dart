/// Usage tracking models and key derivation.
library;

import 'dart:convert';

import 'normalization.dart';

/// Surface where a prompt copy happened.
enum LibraryCopySurface {
  /// Full macOS library window.
  desktop,

  /// macOS quick access panel.
  quickPanel,

  /// iPhone library surface.
  mobile,

  /// Caller did not identify the surface.
  unknown;

  /// Stable wire value stored in SQLite and JSONL.
  String get wireName => switch (this) {
    LibraryCopySurface.desktop => 'desktop',
    LibraryCopySurface.quickPanel => 'quick_panel',
    LibraryCopySurface.mobile => 'mobile',
    LibraryCopySurface.unknown => 'unknown',
  };

  /// Parses a stored wire value, falling back to [unknown].
  static LibraryCopySurface fromWireName(String? value) => switch (value) {
    'desktop' => LibraryCopySurface.desktop,
    'quick_panel' => LibraryCopySurface.quickPanel,
    'mobile' => LibraryCopySurface.mobile,
    _ => LibraryCopySurface.unknown,
  };
}

/// Derives a stable, injective usage key for an entry.
///
/// An explicit nonempty [sourceKey] becomes `path:<sourceKey>`. Otherwise the
/// normalized category name (empty when uncategorized) and normalized title
/// form `entry:<category>|<title>` with backslash and pipe escaped.
String deriveUsageKey({
  String? sourceKey,
  String? categoryName,
  required String title,
}) {
  if (sourceKey != null && sourceKey.isNotEmpty) {
    return 'path:$sourceKey';
  }
  final normalizedCategory = normalizeMetadataName(categoryName ?? '');
  final normalizedTitle = normalizeMetadataName(title);
  return 'entry:${escapeUsageKeySegment(normalizedCategory)}'
      '|${escapeUsageKeySegment(normalizedTitle)}';
}

/// Escapes one usage key segment so the pipe separator stays unambiguous.
String escapeUsageKeySegment(String value) {
  return value.replaceAll(r'\', r'\\').replaceAll('|', r'\|');
}

/// Accumulated usage aggregate for one usage key.
final class LibraryUsageStats {
  /// Creates usage aggregate.
  const LibraryUsageStats({
    required this.usageKey,
    required this.copyCount,
    required this.lastCopiedAt,
  });

  /// Stable usage key.
  final String usageKey;

  /// Number of successful copies recorded for the key.
  final int copyCount;

  /// Latest successful copy timestamp, if any.
  final DateTime? lastCopiedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryUsageStats &&
          other.usageKey == usageKey &&
          other.copyCount == copyCount &&
          other.lastCopiedAt == lastCopiedAt);

  @override
  int get hashCode => Object.hash(usageKey, copyCount, lastCopiedAt);

  @override
  String toString() =>
      'LibraryUsageStats(usageKey: $usageKey, copyCount: $copyCount,'
      ' lastCopiedAt: $lastCopiedAt)';
}

/// One timestamped copy event.
final class LibraryUsageEvent {
  /// Creates usage event.
  const LibraryUsageEvent({
    required this.timestamp,
    required this.usageKey,
    required this.entryId,
    required this.title,
    required this.categoryName,
    required this.surface,
  });

  /// Copy time in UTC with second precision.
  final DateTime timestamp;

  /// Stable usage key of the copied entry.
  final String usageKey;

  /// Identifier of the copied entry at copy time.
  final String entryId;

  /// Title of the copied entry at copy time.
  final String title;

  /// Category name at copy time; null for uncategorized entries.
  final String? categoryName;

  /// Surface where the copy happened.
  final LibraryCopySurface surface;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryUsageEvent &&
          other.timestamp == timestamp &&
          other.usageKey == usageKey &&
          other.entryId == entryId &&
          other.title == title &&
          other.categoryName == categoryName &&
          other.surface == surface);

  @override
  int get hashCode =>
      Object.hash(timestamp, usageKey, entryId, title, categoryName, surface);

  @override
  String toString() =>
      'LibraryUsageEvent(timestamp: $timestamp, usageKey: $usageKey,'
      ' entryId: $entryId, title: $title, categoryName: $categoryName,'
      ' surface: $surface)';
}

/// Formats a UTC timestamp with second precision as `YYYY-MM-DDTHH:mm:ssZ`.
String formatUsageTimestamp(DateTime value) {
  final utc = value.toUtc();
  String two(int part) => part.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-'
      '${two(utc.day)}T${two(utc.hour)}:${two(utc.minute)}:'
      '${two(utc.second)}Z';
}

/// Truncates a timestamp to whole UTC seconds.
DateTime truncateUsageTimestamp(DateTime value) {
  final utc = value.toUtc();
  return DateTime.utc(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
    utc.second,
  );
}

/// Serializes one usage event as a compact JSON line without a line break.
///
/// The prompt body is never part of the event and cannot be logged here.
String formatUsageEventJsonLine(LibraryUsageEvent event) {
  return jsonEncode(<String, Object?>{
    'timestamp': formatUsageTimestamp(event.timestamp),
    'usageKey': event.usageKey,
    'entryId': event.entryId,
    'title': event.title,
    'categoryName': event.categoryName,
    'surface': event.surface.wireName,
  });
}
