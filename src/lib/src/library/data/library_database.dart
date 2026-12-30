/// Local database schema.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/library_usage.dart';

part 'library_database.g.dart';

/// Entries database table.
class Entries extends Table {
  /// Primary key column.
  TextColumn get id => text()();

  /// Title column.
  TextColumn get title => text()();

  /// Body column.
  TextColumn get body => text()();

  /// Keyword column.
  TextColumn get keyword => text().nullable()();

  /// Category foreign key column.
  TextColumn get categoryId => text().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Favorite flag column.
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();

  /// Archived flag column.
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  /// Creation timestamp column.
  DateTimeColumn get createdAt => dateTime()();

  /// Update timestamp column.
  DateTimeColumn get updatedAt => dateTime()();

  /// Copied timestamp column.
  DateTimeColumn get lastCopiedAt => dateTime().nullable()();

  /// Successful copy counter column.
  IntColumn get copyCount => integer().withDefault(const Constant(0))();

  /// Stable directory import source key column.
  TextColumn get sourceKey => text().nullable()();

  /// Primary key constraint.
  @override
  Set<Column> get primaryKey => {id};
}

/// Categories database table.
class Categories extends Table {
  /// Primary key column.
  TextColumn get id => text()();

  /// Category name column.
  TextColumn get name => text()();

  /// Normalized name column.
  TextColumn get normalizedName => text().unique()();

  /// Sort order column.
  IntColumn get sortOrder => integer()();

  /// Creation timestamp column.
  DateTimeColumn get createdAt => dateTime()();

  /// Primary key constraint.
  @override
  Set<Column> get primaryKey => {id};
}

/// Tags database table.
class Tags extends Table {
  /// Primary key column.
  TextColumn get id => text()();

  /// Tag name column.
  TextColumn get name => text()();

  /// Normalized name column.
  TextColumn get normalizedName => text().unique()();

  /// Creation timestamp column.
  DateTimeColumn get createdAt => dateTime()();

  /// Primary key constraint.
  @override
  Set<Column> get primaryKey => {id};
}

/// Entry tag join table.
class EntryTags extends Table {
  /// Entry foreign key column.
  TextColumn get entryId =>
      text().references(Entries, #id, onDelete: KeyAction.cascade)();

  /// Tag foreign key column.
  TextColumn get tagId =>
      text().references(Tags, #id, onDelete: KeyAction.cascade)();

  /// Primary key constraint.
  @override
  Set<Column> get primaryKey => {entryId, tagId};
}

/// Usage aggregate table keyed by stable usage key.
class UsageStats extends Table {
  /// Primary usage key column.
  TextColumn get usageKey => text()();

  /// Accumulated successful copy count column.
  IntColumn get copyCount => integer()();

  /// Latest successful copy timestamp column.
  DateTimeColumn get lastCopiedAt => dateTime().nullable()();

  /// Primary key constraint.
  @override
  Set<Column> get primaryKey => {usageKey};
}

/// Timestamped copy event table.
class UsageEvents extends Table {
  /// Autoincrementing event identifier column.
  IntColumn get id => integer().autoIncrement()();

  /// Copy timestamp column.
  DateTimeColumn get timestamp => dateTime()();

  /// Stable usage key column.
  TextColumn get usageKey => text()();

  /// Entry identifier at copy time column.
  TextColumn get entryId => text()();

  /// Entry title at copy time column.
  TextColumn get title => text()();

  /// Category name at copy time column.
  TextColumn get categoryName => text().nullable()();

  /// Copy surface wire value column.
  TextColumn get surface => text()();
}

/// Drift library database.
@DriftDatabase(
  tables: [Entries, Categories, Tags, EntryTags, UsageStats, UsageEvents],
)
class LibraryDatabase extends _$LibraryDatabase {
  /// Creates database instance.
  LibraryDatabase() : super(_openConnection());

  /// Creates testing database.
  LibraryDatabase.forTesting(super.executor);

  /// Database schema version.
  @override
  int get schemaVersion => 2;

  /// Database migration strategy.
  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (m) async {
        await m.createAll();
      },
      onUpgrade: (m, from, to) async {
        if (from < 2) {
          await m.addColumn(entries, entries.copyCount);
          await m.addColumn(entries, entries.sourceKey);
          await m.createTable(usageStats);
          await m.createTable(usageEvents);
          await _backfillUsageStatsFromEntries();
        }
      },
      beforeOpen: (details) async {
        await customStatement('PRAGMA foreign_keys = ON;');
      },
    );
  }

  /// Backfills usage aggregates for v1 entries with a copy timestamp.
  Future<void> _backfillUsageStatsFromEntries() async {
    final categoryNames = <String, String>{
      for (final category in await select(categories).get())
        category.id: category.name,
    };
    final aggregates = <String, ({int copyCount, DateTime lastCopiedAt})>{};
    for (final row in await select(entries).get()) {
      final lastCopiedAt = row.lastCopiedAt?.toUtc();
      if (lastCopiedAt == null) {
        continue;
      }
      final categoryName = row.categoryId == null
          ? null
          : categoryNames[row.categoryId];
      final usageKey = deriveUsageKey(
        categoryName: categoryName,
        title: row.title,
      );
      final previous = aggregates[usageKey];
      final nextCount = (previous?.copyCount ?? 0) + 1;
      final nextLastCopiedAt =
          previous == null || lastCopiedAt.isAfter(previous.lastCopiedAt)
          ? lastCopiedAt
          : previous.lastCopiedAt;
      aggregates[usageKey] = (
        copyCount: nextCount,
        lastCopiedAt: nextLastCopiedAt,
      );
    }
    for (final MapEntry(key: usageKey, value: aggregate)
        in aggregates.entries) {
      await into(usageStats).insert(
        UsageStatsCompanion.insert(
          usageKey: usageKey,
          copyCount: aggregate.copyCount,
          lastCopiedAt: Value(aggregate.lastCopiedAt),
        ),
        mode: InsertMode.insertOrReplace,
      );
    }
    await customStatement(
      'UPDATE entries SET copy_count = 1 WHERE last_copied_at IS NOT NULL;',
    );
  }
}

/// Opens database connection.
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationSupportDirectory();
    await dbFolder.create(recursive: true);
    final file = File(p.join(dbFolder.path, 'prompt_library.sqlite'));
    return NativeDatabase(file);
  });
}
