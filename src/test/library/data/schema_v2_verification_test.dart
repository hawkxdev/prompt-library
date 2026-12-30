/// Schema v2 verification and migration tests.
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prompt_library/src/library/data/drift_library_repository.dart';
import 'package:prompt_library/src/library/data/library_database.dart'
    hide Entry, Category, Tag;
import 'package:prompt_library/src/library/models/library_usage.dart';

import '../../generated_migrations/schema.dart';
import '../../generated_migrations/schema_v2.dart' as v2;

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('Schema V2 Verification', () {
    test('migrates literal v1 rows into schema v2 with defaults', () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      final schema = await verifier.schemaAt(1);
      final raw = schema.rawDatabase;
      final createdAt =
          DateTime.utc(2026, 8, 24, 12).millisecondsSinceEpoch ~/ 1000;
      final copiedAt =
          DateTime.utc(2026, 8, 25, 13).millisecondsSinceEpoch ~/ 1000;

      raw.execute(
        'INSERT INTO categories '
        '(id, name, normalized_name, sort_order, created_at) '
        "VALUES ('v1-cat-1', 'Productivity', 'productivity', 0, ?);",
        [createdAt],
      );
      raw.execute(
        'INSERT INTO tags '
        '(id, name, normalized_name, created_at) '
        "VALUES ('v1-tag-1', 'Work', 'work', ?);",
        [createdAt],
      );
      raw.execute(
        'INSERT INTO entries '
        '(id, title, body, keyword, category_id, is_favorite, is_archived, '
        'created_at, updated_at, last_copied_at) '
        "VALUES ('v1-entry-1', 'Daily Standup', 'Body one', NULL, "
        "'v1-cat-1', 0, 0, ?, ?, ?);",
        [createdAt, createdAt, copiedAt],
      );
      raw.execute(
        'INSERT INTO entries '
        '(id, title, body, keyword, category_id, is_favorite, is_archived, '
        'created_at, updated_at, last_copied_at) '
        "VALUES ('v1-entry-2', 'Uncategorized', 'Body two', NULL, NULL, "
        '0, 0, ?, ?, NULL);',
        [createdAt, createdAt],
      );
      raw.execute(
        'INSERT INTO entry_tags (entry_id, tag_id) '
        "VALUES ('v1-entry-1', 'v1-tag-1');",
      );

      final db = LibraryDatabase.forTesting(schema.newConnection());
      await verifier.migrateAndValidate(db, 2);

      final repository = DriftLibraryRepository(db);
      final snapshot = await repository.getSnapshot();
      expect(snapshot.entries.map((entry) => entry.id).toSet(), {
        'v1-entry-1',
        'v1-entry-2',
      });
      final standby = snapshot.entries.singleWhere(
        (entry) => entry.id == 'v1-entry-1',
      );
      expect(standby.title, 'Daily Standup');
      expect(standby.categoryId, 'v1-cat-1');
      expect(standby.tagIds, ['v1-tag-1']);
      expect(standby.lastCopiedAt, DateTime.utc(2026, 8, 25, 13));

      final stats = await repository.getUsageStats();
      expect(
        stats,
        contains(
          LibraryUsageStats(
            usageKey: 'entry:productivity|daily standup',
            copyCount: 1,
            lastCopiedAt: DateTime.utc(2026, 8, 25, 13),
          ),
        ),
      );
      expect(stats, hasLength(1));

      final rows = await db.select(db.entries).get();
      final migrated = rows.singleWhere((row) => row.id == 'v1-entry-1');
      final uncopied = rows.singleWhere((row) => row.id == 'v1-entry-2');
      expect(migrated.copyCount, 1);
      expect(migrated.sourceKey, isNull);
      expect(uncopied.copyCount, 0);
      expect(uncopied.sourceKey, isNull);
      expect(await repository.getUsageEvents(), isEmpty);

      await db.close();
    });

    test('validates current schema self-consistency', () async {
      final db = LibraryDatabase.forTesting(NativeDatabase.memory());

      await db.validateDatabaseSchema();
      expect(db.schemaVersion, 2);
      await db.close();
    });

    test(
      'instantiates generated DatabaseAtV2 and validates metadata',
      () async {
        final verifier = SchemaVerifier(GeneratedHelper());
        final schema = await verifier.schemaAt(2);
        final v2Db = v2.DatabaseAtV2(schema.newConnection());

        expect(v2Db.schemaVersion, 2);
        expect(v2Db.allTables.map((t) => t.actualTableName).toSet(), {
          'categories',
          'entries',
          'tags',
          'entry_tags',
          'usage_stats',
          'usage_events',
        });

        await v2Db.close();
      },
    );
  });
}
