/// Repository usage tracking and preservation tests.
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:prompt_library/src/library/data/drift_library_repository.dart';
import 'package:prompt_library/src/library/data/library_database.dart'
    hide Entry, Category, Tag;
import 'package:prompt_library/src/library/data/usage_event_log.dart';
import 'package:prompt_library/src/library/models/category.dart';
import 'package:prompt_library/src/library/models/entry.dart';
import 'package:prompt_library/src/library/models/entry_input.dart';
import 'package:prompt_library/src/library/models/library_failure.dart';
import 'package:prompt_library/src/library/models/library_snapshot.dart';
import 'package:prompt_library/src/library/models/library_usage.dart';

import '../../generated_migrations/schema_v1.dart' as v1;

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('Repository usage tracking', () {
    late LibraryDatabase db;
    late _RecordingUsageLog log;
    late DateTime now;
    late DriftLibraryRepository repository;

    setUp(() {
      db = LibraryDatabase.forTesting(NativeDatabase.memory());
      log = _RecordingUsageLog();
      now = DateTime.utc(2026, 9, 1, 9);
      repository = DriftLibraryRepository(db, clock: () => now, usageLog: log);
    });

    tearDown(() async {
      await db.close();
    });

    test('markCopied records timestamp, counts, event and log', () async {
      final category = await repository.createCategory('Productivity');
      final entry = await repository.createEntry(
        EntryInput(
          title: 'Daily Prompt',
          body: 'SECRET BODY TEXT',
          categoryId: category.id,
        ),
      );
      final updatedBefore = (await db.select(db.entries).getSingle()).updatedAt;

      now = DateTime.utc(2026, 9, 1, 10, 11, 12, 999, 999);
      await repository.markCopied(
        entry.id,
        surface: LibraryCopySurface.desktop,
      );

      final truncated = DateTime.utc(2026, 9, 1, 10, 11, 12);
      final row = await db.select(db.entries).getSingle();
      expect(row.lastCopiedAt?.toUtc(), truncated);
      expect(row.copyCount, 1);
      expect(row.updatedAt.toUtc(), updatedBefore.toUtc());
      expect(row.sourceKey, isNull);

      final snapshot = await repository.getSnapshot();
      expect(snapshot.entries.single.lastCopiedAt, truncated);

      final expectedEvent = LibraryUsageEvent(
        timestamp: truncated,
        usageKey: 'entry:productivity|daily prompt',
        entryId: entry.id,
        title: 'Daily Prompt',
        categoryName: 'Productivity',
        surface: LibraryCopySurface.desktop,
      );
      expect(await repository.getUsageStats(), [
        LibraryUsageStats(
          usageKey: 'entry:productivity|daily prompt',
          copyCount: 1,
          lastCopiedAt: truncated,
        ),
      ]);
      expect(await repository.getUsageEvents(), [expectedEvent]);
      expect(log.events, [expectedEvent]);

      now = DateTime.utc(2026, 9, 1, 10, 11, 13);
      await repository.markCopied(
        entry.id,
        surface: LibraryCopySurface.quickPanel,
      );

      final secondRow = await db.select(db.entries).getSingle();
      expect(secondRow.copyCount, 2);
      expect(secondRow.updatedAt.toUtc(), updatedBefore.toUtc());
      final stats = await repository.getUsageStats();
      expect(stats, hasLength(1));
      expect(stats.single.copyCount, 2);
      expect(stats.single.lastCopiedAt, DateTime.utc(2026, 9, 1, 10, 11, 13));
      final events = await repository.getUsageEvents();
      expect(events, hasLength(2));
      expect(events.last.surface, LibraryCopySurface.quickPanel);
      expect(events.last.entryId, entry.id);
      expect(log.events, events);
      expect(events.any((event) => event.title.contains('SECRET')), isFalse);
    });

    test('markCopied rejects missing entry without event or log', () async {
      await expectLater(
        repository.markCopied('missing'),
        throwsA(
          isA<EntryNotFoundLibraryFailure>().having(
            (failure) => failure.id,
            'id',
            'missing',
          ),
        ),
      );
      expect(await repository.getUsageEvents(), isEmpty);
      expect(await repository.getUsageStats(), isEmpty);
      expect(log.events, isEmpty);
    });

    test('isolates log failure while metadata persists', () async {
      final entry = await repository.createEntry(
        EntryInput(title: 'Prompt', body: 'Body'),
      );
      log.failWrites = true;
      now = DateTime.utc(2026, 9, 1, 12);

      await expectLater(repository.markCopied(entry.id), completes);

      expect(await repository.getUsageEvents(), hasLength(1));
      expect(await repository.getUsageStats(), hasLength(1));
      expect(log.events, isEmpty);
    });

    test('isolates corrupt and unwritable JSONL through repository', () async {
      final temp = Directory.systemTemp.createTempSync('usage-repo-test-');
      try {
        final path = p.join(temp.path, 'usage_events.jsonl');
        File(path).writeAsStringSync('corrupt line\n');
        final fileRepository = DriftLibraryRepository(
          db,
          clock: () => DateTime.utc(2026, 9, 1, 12),
          usageLog: UsageEventJsonlLog(path: path),
        );
        final entry = await fileRepository.createEntry(
          EntryInput(title: 'Daily Prompt', body: 'SECRET BODY TEXT'),
        );

        await expectLater(fileRepository.markCopied(entry.id), completes);

        final lines = File(path).readAsStringSync().split('\n');
        expect(lines[0], 'corrupt line');
        expect(lines[1], contains('"usageKey":"entry:|daily prompt"'));
        expect(lines[1], contains('"surface":"unknown"'));
        expect(lines[1], isNot(contains('SECRET BODY TEXT')));
        expect(lines[1], isNot(contains('body')));

        final blockedPath = p.join(temp.path, 'blocked');
        Directory(blockedPath).createSync();
        final blockedRepository = DriftLibraryRepository(
          db,
          clock: () => DateTime.utc(2026, 9, 1, 12),
          usageLog: UsageEventJsonlLog(path: blockedPath),
        );
        await expectLater(blockedRepository.markCopied(entry.id), completes);
      } finally {
        temp.deleteSync(recursive: true);
      }
    });

    test('markCopied syncs entry count with higher aggregate count', () async {
      final category = await repository.createCategory('Coding');
      final first = await repository.createEntry(
        EntryInput(
          title: 'Review Checklist',
          body: 'Body',
          categoryId: category.id,
        ),
      );
      now = DateTime.utc(2026, 9, 1, 10);
      await repository.markCopied(first.id);
      now = DateTime.utc(2026, 9, 1, 10, 1);
      await repository.markCopied(first.id);
      await repository.deleteEntry(first.id);

      final recreated = await repository.createEntry(
        EntryInput(
          title: 'Review Checklist',
          body: 'Body',
          categoryId: category.id,
        ),
      );
      now = DateTime.utc(2026, 9, 1, 10, 2);
      await repository.markCopied(recreated.id);

      final row = await db.select(db.entries).getSingle();
      expect(row.id, recreated.id);
      expect(row.copyCount, 3);
      final stats = await repository.getUsageStats();
      expect(stats.single.copyCount, 3);
      expect(stats.single.lastCopiedAt, DateTime.utc(2026, 9, 1, 10, 2));
    });

    test('restoreSnapshot stays exact while usage tables survive', () async {
      final category = await repository.createCategory('Coding');
      final entry = await repository.createEntry(
        EntryInput(
          title: 'Review Checklist',
          body: 'Exact restored body',
          categoryId: category.id,
        ),
      );
      now = DateTime.utc(2026, 9, 1, 10);
      await repository.markCopied(entry.id);
      now = DateTime.utc(2026, 9, 1, 11);
      await repository.markCopied(entry.id, surface: LibraryCopySurface.mobile);

      final current = await repository.getSnapshot();
      final statsBefore = await repository.getUsageStats();
      final eventsBefore = await repository.getUsageEvents();

      final restoredLastCopiedAt = DateTime.utc(2025, 1, 2, 3, 4, 5);
      final replacement = LibrarySnapshot(
        entries: [
          Entry(
            id: entry.id,
            title: 'Review Checklist',
            body: 'Exact restored body',
            categoryId: category.id,
            isFavorite: true,
            createdAt: DateTime.utc(2025, 1, 1),
            updatedAt: DateTime.utc(2025, 1, 2),
            lastCopiedAt: restoredLastCopiedAt,
          ),
        ],
        categories: [category],
      );

      final restored = await repository.restoreSnapshot(
        expectedCurrent: current,
        replacement: replacement,
      );

      expect(restored, replacement);
      expect(restored.entries.single.lastCopiedAt, restoredLastCopiedAt);
      expect(await repository.getUsageStats(), statsBefore);
      expect(await repository.getUsageEvents(), eventsBefore);

      final restoredRow = await db.select(db.entries).getSingle();
      expect(restoredRow.copyCount, 2);
      expect(restoredRow.sourceKey, isNull);

      now = DateTime.utc(2026, 9, 1, 12);
      await repository.markCopied(entry.id);
      final updatedStats = await repository.getUsageStats();
      expect(updatedStats.single.copyCount, 3);
      expect(updatedStats.single.lastCopiedAt, DateTime.utc(2026, 9, 1, 12));
      expect(await repository.getUsageEvents(), hasLength(3));
    });
  });

  group('File-backed usage persistence', () {
    test(
      'migrates v1, writes JSONL and preserves usage across reopen',
      () async {
        final temp = await Directory.systemTemp.createTemp('usage-file-test-');
        try {
          final dbFile = File(p.join(temp.path, 'prompt_library.sqlite'));
          final jsonlFile = File(p.join(temp.path, 'usage_events.jsonl'));
          final createdSeconds =
              DateTime.utc(2026, 8, 24, 12).millisecondsSinceEpoch ~/ 1000;
          final copiedFirst =
              DateTime.utc(2026, 8, 25, 13).millisecondsSinceEpoch ~/ 1000;

          final legacy = v1.DatabaseAtV1(NativeDatabase(dbFile));
          await legacy.customStatement(
            'INSERT INTO categories '
            '(id, name, normalized_name, sort_order, created_at) VALUES '
            "('legacy-cat', 'Coding', 'coding', 0, $createdSeconds);",
          );
          await legacy.customStatement(
            'INSERT INTO entries '
            '(id, title, body, keyword, category_id, is_favorite, is_archived, '
            'created_at, updated_at, last_copied_at) VALUES '
            "('legacy-entry', 'Review Checklist', 'Legacy body', NULL, "
            "'legacy-cat', 0, 0, $createdSeconds, $createdSeconds, "
            '$copiedFirst);',
          );
          await legacy.close();

          var now = DateTime.utc(2026, 9, 1, 10, 0, 0, 900);
          var database = LibraryDatabase.forTesting(NativeDatabase(dbFile));
          var repository = DriftLibraryRepository(
            database,
            clock: () => now,
            usageLog: UsageEventJsonlLog(path: jsonlFile.path),
          );

          final migrated = await repository.getSnapshot();
          expect(migrated.entries.single.title, 'Review Checklist');
          expect(
            migrated.entries.single.lastCopiedAt,
            DateTime.utc(2026, 8, 25, 13),
          );
          expect(database.schemaVersion, 2);
          final versionRow = await database
              .customSelect('PRAGMA user_version;')
              .getSingle();
          expect(versionRow.read<int>('user_version'), 2);
          expect(await repository.getUsageStats(), [
            LibraryUsageStats(
              usageKey: 'entry:coding|review checklist',
              copyCount: 1,
              lastCopiedAt: DateTime.utc(2026, 8, 25, 13),
            ),
          ]);
          expect(await repository.getUsageEvents(), isEmpty);
          final migratedRow = await database
              .select(database.entries)
              .getSingle();
          expect(migratedRow.copyCount, 1);
          expect(migratedRow.sourceKey, isNull);

          await repository.markCopied(
            'legacy-entry',
            surface: LibraryCopySurface.desktop,
          );
          final statsAfterCopy = await repository.getUsageStats();
          expect(statsAfterCopy.single.copyCount, 2);
          expect(
            statsAfterCopy.single.lastCopiedAt,
            DateTime.utc(2026, 9, 1, 10),
          );
          expect(
            jsonlFile.readAsStringSync(),
            contains('"timestamp":"2026-09-01T10:00:00Z"'),
          );
          expect(
            jsonlFile.readAsStringSync(),
            contains('"usageKey":"entry:coding|review checklist"'),
          );
          expect(jsonlFile.readAsStringSync(), isNot(contains('Legacy body')));

          final current = await repository.getSnapshot();
          final replacementCategory = Category(
            id: 'import-cat',
            name: 'Coding',
            normalizedName: 'coding',
            sortOrder: 0,
            createdAt: DateTime.utc(2026, 9, 2),
          );
          final replacement = LibrarySnapshot(
            entries: [
              Entry(
                id: 'import-entry',
                title: 'Review Checklist',
                body: 'Imported body',
                categoryId: replacementCategory.id,
                createdAt: DateTime.utc(2026, 9, 2),
                updatedAt: DateTime.utc(2026, 9, 2),
              ),
            ],
            categories: [replacementCategory],
          );
          await repository.replaceLibraryPreservingUsage(
            expectedCurrent: current,
            replacement: replacement,
            sourceKeys: const {'import-entry': 'coding/review-checklist.md'},
          );
          now = DateTime.utc(2026, 9, 1, 11);
          await repository.markCopied(
            'import-entry',
            surface: LibraryCopySurface.mobile,
          );

          final savedStats = await repository.getUsageStats();
          final savedEvents = await repository.getUsageEvents();
          expect(
            savedStats
                .singleWhere(
                  (stat) => stat.usageKey == 'path:coding/review-checklist.md',
                )
                .copyCount,
            3,
          );
          expect(savedEvents, hasLength(2));
          expect(
            jsonlFile.readAsLinesSync().where((line) => line.isNotEmpty),
            hasLength(2),
          );

          await database.close();
          database = LibraryDatabase.forTesting(NativeDatabase(dbFile));
          repository = DriftLibraryRepository(
            database,
            clock: () => now,
            usageLog: UsageEventJsonlLog(path: jsonlFile.path),
          );

          final reopened = await repository.getSnapshot();
          expect(reopened.entries.single.id, 'import-entry');
          expect(reopened.entries.single.title, 'Review Checklist');
          expect(reopened.entries.single.body, 'Imported body');
          expect(
            reopened.entries.single.lastCopiedAt,
            DateTime.utc(2026, 9, 1, 11),
          );
          expect(await repository.getUsageStats(), savedStats);
          expect(await repository.getUsageEvents(), savedEvents);
          final reopenedRow = await database
              .select(database.entries)
              .getSingle();
          expect(reopenedRow.sourceKey, 'coding/review-checklist.md');
          expect(reopenedRow.copyCount, 3);
          expect(
            reopenedRow.lastCopiedAt?.toUtc(),
            DateTime.utc(2026, 9, 1, 11),
          );

          await database.close();
        } finally {
          if (temp.existsSync()) {
            temp.deleteSync(recursive: true);
          }
        }
      },
    );
  });

  group('Usage-preserving replacement', () {
    late LibraryDatabase db;
    late _RecordingUsageLog log;
    late DateTime now;
    late DriftLibraryRepository repository;

    setUp(() {
      db = LibraryDatabase.forTesting(NativeDatabase.memory());
      log = _RecordingUsageLog();
      now = DateTime.utc(2026, 9, 1, 9);
      repository = DriftLibraryRepository(db, clock: () => now, usageLog: log);
    });

    tearDown(() async {
      await db.close();
    });

    test('re-links aggregate stats by source key then fallback key', () async {
      final oldCategory = await repository.createCategory('Coding');
      final review = await repository.createEntry(
        EntryInput(
          title: 'Review Checklist',
          body: 'Review body',
          categoryId: oldCategory.id,
        ),
      );
      final other = await repository.createEntry(
        EntryInput(
          title: 'Other',
          body: 'Other body',
          categoryId: oldCategory.id,
        ),
      );
      final scratch = await repository.createEntry(
        EntryInput(title: 'Scratch', body: 'Scratch body'),
      );

      final reviewFirst = DateTime.utc(2026, 9, 1, 10);
      final reviewSecond = DateTime.utc(2026, 9, 1, 10, 1);
      final otherCopy = DateTime.utc(2026, 9, 1, 10, 2);
      final scratchCopy = DateTime.utc(2026, 9, 1, 10, 3);
      now = reviewFirst;
      await repository.markCopied(review.id);
      now = reviewSecond;
      await repository.markCopied(review.id);
      now = otherCopy;
      await repository.markCopied(other.id);
      now = scratchCopy;
      await repository.markCopied(scratch.id);

      final current = await repository.getSnapshot();
      final eventsBefore = await repository.getUsageEvents();
      expect(eventsBefore, hasLength(4));

      final replacementCategory = Category(
        id: 'cat-new',
        name: 'Coding',
        normalizedName: 'coding',
        sortOrder: 0,
        createdAt: DateTime.utc(2026, 9, 2),
      );
      final replacement = LibrarySnapshot(
        entries: [
          Entry(
            id: 'md-review',
            title: 'Review Checklist',
            body: 'Review body imported',
            categoryId: replacementCategory.id,
            createdAt: DateTime.utc(2026, 9, 2),
            updatedAt: DateTime.utc(2026, 9, 2),
          ),
          Entry(
            id: 'md-other',
            title: 'Other',
            body: 'Other body imported',
            categoryId: replacementCategory.id,
            createdAt: DateTime.utc(2026, 9, 2),
            updatedAt: DateTime.utc(2026, 9, 2),
          ),
          Entry(
            id: 'md-scratch',
            title: 'Scratch',
            body: 'Scratch body imported',
            createdAt: DateTime.utc(2026, 9, 2),
            updatedAt: DateTime.utc(2026, 9, 2),
          ),
        ],
        categories: [replacementCategory],
      );

      final replaced = await repository.replaceLibraryPreservingUsage(
        expectedCurrent: current,
        replacement: replacement,
        sourceKeys: const {
          'md-review': 'coding/review-checklist.md',
          'md-other': 'coding/other.md',
          'md-scratch': 'misc/scratch.md',
        },
      );

      final byId = {for (final entry in replaced.entries) entry.id: entry};
      expect(byId['md-review']!.lastCopiedAt, reviewSecond);
      expect(byId['md-other']!.lastCopiedAt, otherCopy);
      expect(byId['md-scratch']!.lastCopiedAt, scratchCopy);
      expect(byId['md-review']!.body, 'Review body imported');
      expect(replaced.categories.single.id, 'cat-new');

      final stats = await repository.getUsageStats();
      final statsByKey = {for (final stat in stats) stat.usageKey: stat};
      expect(statsByKey['path:coding/review-checklist.md']!.copyCount, 2);
      expect(
        statsByKey['path:coding/review-checklist.md']!.lastCopiedAt,
        reviewSecond,
      );
      expect(statsByKey['path:coding/other.md']!.copyCount, 1);
      expect(statsByKey['path:coding/other.md']!.lastCopiedAt, otherCopy);
      expect(statsByKey['path:misc/scratch.md']!.copyCount, 1);
      expect(statsByKey['path:misc/scratch.md']!.lastCopiedAt, scratchCopy);
      expect(await repository.getUsageEvents(), eventsBefore);

      final rows = await db.select(db.entries).get();
      final rowsById = {for (final row in rows) row.id: row};
      expect(rowsById['md-review']!.sourceKey, 'coding/review-checklist.md');
      expect(rowsById['md-review']!.copyCount, 2);
      expect(rowsById['md-other']!.sourceKey, 'coding/other.md');
      expect(rowsById['md-other']!.copyCount, 1);
      expect(rowsById['md-scratch']!.sourceKey, 'misc/scratch.md');
      expect(rowsById['md-scratch']!.copyCount, 1);

      now = DateTime.utc(2026, 9, 1, 11);
      await repository.markCopied(
        'md-review',
        surface: LibraryCopySurface.mobile,
      );
      final copiedEvent = log.events.last;
      expect(copiedEvent.usageKey, 'path:coding/review-checklist.md');
      expect(copiedEvent.surface, LibraryCopySurface.mobile);
      final statsAfterCopy = {
        for (final stat in await repository.getUsageStats())
          stat.usageKey: stat,
      };
      expect(statsAfterCopy['path:coding/review-checklist.md']!.copyCount, 3);

      final afterCopy = await repository.getSnapshot();
      final replacementAgain = LibrarySnapshot(
        entries: [
          Entry(
            id: 'md-renamed',
            title: 'Renamed Review',
            body: 'Renamed body',
            categoryId: replacementCategory.id,
            createdAt: DateTime.utc(2026, 9, 3),
            updatedAt: DateTime.utc(2026, 9, 3),
          ),
        ],
        categories: [replacementCategory],
      );
      final replacedAgain = await repository.replaceLibraryPreservingUsage(
        expectedCurrent: afterCopy,
        replacement: replacementAgain,
        sourceKeys: const {'md-renamed': 'coding/review-checklist.md'},
      );
      expect(
        replacedAgain.entries.single.lastCopiedAt,
        DateTime.utc(2026, 9, 1, 11),
      );
      expect(await repository.getUsageEvents(), hasLength(5));

      await expectLater(
        repository.replaceLibraryPreservingUsage(
          expectedCurrent: current,
          replacement: replacementAgain,
          sourceKeys: const {'md-renamed': 'coding/review-checklist.md'},
        ),
        throwsA(isA<StaleSnapshotLibraryFailure>()),
      );
      expect(await repository.getSnapshot(), replacedAgain);
      expect(await repository.getUsageEvents(), hasLength(5));
    });

    test('rejects invalid references without changing existing rows', () async {
      final entry = await repository.createEntry(
        EntryInput(title: 'Keep', body: 'Keep body'),
      );
      final current = await repository.getSnapshot();
      final invalid = LibrarySnapshot(
        entries: [
          Entry(
            id: 'invalid',
            title: 'Invalid',
            body: 'Invalid body',
            categoryId: 'missing-category',
            createdAt: DateTime.utc(2026, 9, 2),
            updatedAt: DateTime.utc(2026, 9, 2),
          ),
        ],
      );

      await expectLater(
        repository.replaceLibraryPreservingUsage(
          expectedCurrent: current,
          replacement: invalid,
        ),
        throwsA(isA<InvalidInputLibraryFailure>()),
      );
      expect((await repository.getSnapshot()).entries.single.id, entry.id);
      expect(await db.select(db.entries).get(), hasLength(1));
    });
  });
}

/// Recording usage log with switchable failure.
final class _RecordingUsageLog implements UsageEventLog {
  final List<LibraryUsageEvent> events = [];
  bool failWrites = false;

  @override
  Future<void> append(LibraryUsageEvent event) async {
    if (failWrites) {
      throw StateError('log write failed');
    }
    events.add(event);
  }
}
