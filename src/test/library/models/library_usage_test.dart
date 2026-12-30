/// Usage key and event formatting tests.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:prompt_library/src/library/models/library_usage.dart';

void main() {
  group('deriveUsageKey', () {
    test('uses explicit source key verbatim', () {
      expect(
        deriveUsageKey(
          sourceKey: 'coding/review-checklist.md',
          categoryName: 'Coding',
          title: 'Review Checklist',
        ),
        'path:coding/review-checklist.md',
      );
      expect(
        deriveUsageKey(
          sourceKey: 'Mixed/Case.md',
          categoryName: null,
          title: 'Ignored',
        ),
        'path:Mixed/Case.md',
      );
    });

    test('normalizes fallback category and title with empty uncategorized', () {
      expect(
        deriveUsageKey(
          categoryName: ' Productivity ',
          title: '  Daily Standup ',
        ),
        'entry:productivity|daily standup',
      );
      expect(
        deriveUsageKey(categoryName: null, title: '  Daily Standup '),
        'entry:|daily standup',
      );
      expect(
        deriveUsageKey(categoryName: '  ', title: 'Привет Мир'),
        'entry:|привет мир',
      );
    });

    test('falls back when explicit source key is empty', () {
      expect(
        deriveUsageKey(sourceKey: '', categoryName: 'Cat', title: 'Title'),
        'entry:cat|title',
      );
    });

    test('escapes backslash and pipe injectively without NUL', () {
      final titlePipe = deriveUsageKey(categoryName: 'a', title: 'b|c');
      final titleEscapedPipe = deriveUsageKey(
        categoryName: 'a',
        title: r'b\|c',
      );
      final categoryPipe = deriveUsageKey(categoryName: 'a|b', title: 'c');

      expect(titlePipe, r'entry:a|b\|c');
      expect(titlePipe, isNot(titleEscapedPipe));
      expect(titlePipe, isNot(categoryPipe));
      expect(titleEscapedPipe, isNot(categoryPipe));
      expect(titlePipe.contains('\u0000'), isFalse);
      expect(
        deriveUsageKey(categoryName: 'Категория', title: 'Заголовок'),
        'entry:категория|заголовок',
      );
    });
  });

  group('LibraryCopySurface', () {
    test('maps stable wire names', () {
      expect(LibraryCopySurface.desktop.wireName, 'desktop');
      expect(LibraryCopySurface.quickPanel.wireName, 'quick_panel');
      expect(LibraryCopySurface.mobile.wireName, 'mobile');
      expect(LibraryCopySurface.unknown.wireName, 'unknown');
      expect(
        LibraryCopySurface.fromWireName('quick_panel'),
        LibraryCopySurface.quickPanel,
      );
      expect(LibraryCopySurface.fromWireName(null), LibraryCopySurface.unknown);
      expect(
        LibraryCopySurface.fromWireName('unexpected'),
        LibraryCopySurface.unknown,
      );
    });
  });

  group('usage event formatting', () {
    test('formats UTC timestamps at second precision', () {
      final timestamp = DateTime.utc(2026, 1, 2, 3, 4, 5, 999, 999);
      expect(formatUsageTimestamp(timestamp), '2026-01-02T03:04:05Z');
      expect(
        formatUsageTimestamp(DateTime.utc(1, 2, 3, 4, 5, 6)),
        '0001-02-03T04:05:06Z',
      );
      expect(
        truncateUsageTimestamp(timestamp),
        DateTime.utc(2026, 1, 2, 3, 4, 5),
      );
    });

    test('serializes compact JSON line with stable keys and no body', () {
      final event = LibraryUsageEvent(
        timestamp: DateTime.utc(2026, 9, 1, 10, 11, 12, 500),
        usageKey: 'entry:coding|review',
        entryId: 'entry-1',
        title: 'Review\nline',
        categoryName: null,
        surface: LibraryCopySurface.quickPanel,
      );

      final line = formatUsageEventJsonLine(event);
      expect(line.contains('\n'), isFalse);
      final decoded = jsonDecode(line) as Map<String, dynamic>;
      expect(decoded.keys.toList(), [
        'timestamp',
        'usageKey',
        'entryId',
        'title',
        'categoryName',
        'surface',
      ]);
      expect(decoded['timestamp'], '2026-09-01T10:11:12Z');
      expect(decoded['usageKey'], 'entry:coding|review');
      expect(decoded['entryId'], 'entry-1');
      expect(decoded['title'], 'Review\nline');
      expect(decoded['categoryName'], isNull);
      expect(decoded['surface'], 'quick_panel');
      expect(line.contains('body'), isFalse);
    });
  });
}
