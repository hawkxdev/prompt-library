/// Architectural boundary tests.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:prompt_library/src/library/data/library_repository.dart';
import 'package:prompt_library/src/library/models/category.dart';
import 'package:prompt_library/src/library/models/entry.dart';
import 'package:prompt_library/src/library/models/entry_input.dart';
import 'package:prompt_library/src/library/models/entry_update.dart';
import 'package:prompt_library/src/library/models/library_snapshot.dart';
import 'package:prompt_library/src/library/models/library_usage.dart';
import 'package:prompt_library/src/library/models/tag.dart';
import 'package:prompt_library/src/library/presentation/derived_visible_entries.dart';
import 'package:prompt_library/src/library/presentation/library_controller.dart';
import 'package:prompt_library/src/library/presentation/library_filter.dart';
import 'package:prompt_library/src/library/presentation/library_state.dart';

/// Boundary test repository.
final class _FakeLibraryRepository implements LibraryRepository {
  @override
  Stream<LibrarySnapshot> watchSnapshot() => const Stream.empty();

  @override
  Future<LibrarySnapshot> getSnapshot() async => const LibrarySnapshot.empty();

  @override
  Future<Entry> createEntry(EntryInput input) => throw UnimplementedError();

  @override
  Future<Entry> updateEntry(String id, EntryInput input) =>
      throw UnimplementedError();

  @override
  Future<LibrarySnapshot> restoreSnapshot({
    required LibrarySnapshot expectedCurrent,
    required LibrarySnapshot replacement,
  }) => throw UnimplementedError();

  @override
  Future<List<Entry>> addRaycastEntries({
    required LibrarySnapshot expectedCurrent,
    required List<RaycastEntryDraft> drafts,
  }) => throw UnimplementedError();

  @override
  Future<Entry> updateEntryDetails(String id, EntryUpdate update) =>
      throw UnimplementedError();

  @override
  Future<void> deleteEntry(String id) => throw UnimplementedError();

  @override
  Future<void> markCopied(
    String id, {
    LibraryCopySurface surface = LibraryCopySurface.unknown,
  }) => throw UnimplementedError();

  @override
  Future<LibrarySnapshot> replaceLibraryPreservingUsage({
    required LibrarySnapshot expectedCurrent,
    required LibrarySnapshot replacement,
    Map<String, String> sourceKeys = const {},
  }) => throw UnimplementedError();

  @override
  Future<List<LibraryUsageStats>> getUsageStats() => throw UnimplementedError();

  @override
  Future<List<LibraryUsageEvent>> getUsageEvents() =>
      throw UnimplementedError();

  @override
  Future<void> setFavorite(String id, {required bool isFavorite}) =>
      throw UnimplementedError();

  @override
  Future<void> setArchived(String id, {required bool isArchived}) =>
      throw UnimplementedError();

  @override
  Future<Category> createCategory(String name) => throw UnimplementedError();

  @override
  Future<Category> renameCategory(String id, String newName) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCategory(String id) => throw UnimplementedError();

  @override
  Future<void> reorderCategories(List<String> orderedCategoryIds) =>
      throw UnimplementedError();

  @override
  Future<Tag> createTag(String name) => throw UnimplementedError();

  @override
  Future<Tag> renameTag(String id, String newName) =>
      throw UnimplementedError();

  @override
  Future<void> deleteTag(String id) => throw UnimplementedError();
}

/// Finds application root directory.
Directory _findAppRoot() {
  var dir = Directory.current;
  if (File('${dir.path}/pubspec.yaml').existsSync() &&
      File('${dir.path}/lib/src/library/models/entry.dart').existsSync()) {
    return dir;
  }
  final sub = Directory('${dir.path}/app');
  if (sub.existsSync() && File('${sub.path}/pubspec.yaml').existsSync()) {
    return sub;
  }
  return dir;
}

void main() {
  group('Architectural Boundaries', () {
    final appRoot = _findAppRoot();

    const expectedModelFiles = [
      'lib/src/library/models/category.dart',
      'lib/src/library/models/entry.dart',
      'lib/src/library/models/entry_input.dart',
      'lib/src/library/models/library_failure.dart',
      'lib/src/library/models/library_snapshot.dart',
      'lib/src/library/models/normalization.dart',
      'lib/src/library/models/tag.dart',
    ];

    const expectedRepositoryFile =
        'lib/src/library/data/library_repository.dart';

    const expectedPresentationFiles = [
      'lib/src/library/presentation/derived_visible_entries.dart',
      'lib/src/library/presentation/library_controller.dart',
      'lib/src/library/presentation/library_filter.dart',
      'lib/src/library/presentation/library_state.dart',
    ];

    const transferIsolatedFiles = [
      'lib/src/library/transfer/markdown_directory_import.dart',
    ];

    final allIsolatedFiles = [
      ...expectedModelFiles,
      expectedRepositoryFile,
      ...expectedPresentationFiles,
      ...transferIsolatedFiles,
    ];

    // === File existence ===
    group('File existence', () {
      for (final relativePath in expectedModelFiles) {
        test('model file exists: $relativePath', () {
          final file = File('${appRoot.path}/$relativePath');
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Expected $relativePath to exist',
          );
        });
      }

      test('repository interface file exists: $expectedRepositoryFile', () {
        final file = File('${appRoot.path}/$expectedRepositoryFile');
        expect(
          file.existsSync(),
          isTrue,
          reason: 'Expected $expectedRepositoryFile to exist',
        );
      });

      for (final relativePath in expectedPresentationFiles) {
        test('presentation file exists: $relativePath', () {
          final file = File('${appRoot.path}/$relativePath');
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Expected $relativePath to exist',
          );
        });
      }
    });

    // === Import isolation ===
    group('Import isolation', () {
      const forbiddenPatterns = [
        'package:drift',
        'package:flutter/',
        'package:flutter_riverpod',
        'dart:io',
      ];

      test('probe detects a known forbidden import', () {
        const source = "import 'package:flutter/widgets.dart';";
        final importRegex = RegExp(
          'import\\s+[\'"].*?package:flutter/.*?[\'"]',
        );

        expect(importRegex.hasMatch(source), isTrue);
      });

      for (final relativePath in allIsolatedFiles) {
        for (final forbidden in forbiddenPatterns) {
          test('$relativePath does not import $forbidden', () {
            final file = File('${appRoot.path}/$relativePath');
            expect(
              file.existsSync(),
              isTrue,
              reason: 'File $relativePath must exist to check imports',
            );
            final content = file.readAsStringSync();
            final importRegex = RegExp('import\\s+[\'"].*?$forbidden.*?[\'"]');
            expect(
              importRegex.hasMatch(content),
              isFalse,
              reason:
                  'File $relativePath contains forbidden import matching $forbidden',
            );
          });
        }
      }
    });

    group('Stage 4 widget boundaries', () {
      const widgetFiles = [
        'lib/src/library/presentation/delete_entry_dialog.dart',
        'lib/src/library/presentation/entry_editor_dialog.dart',
        'lib/src/library/presentation/library_clipboard.dart',
        'lib/src/library/presentation/library_detail.dart',
        'lib/src/library/presentation/library_failure_message.dart',
        'lib/src/library/presentation/library_list.dart',
        'lib/src/library/presentation/library_screen.dart',
        'lib/src/library/presentation/library_shortcuts.dart',
        'lib/src/library/presentation/library_sidebar.dart',
        'lib/src/library/presentation/taxonomy_dialog.dart',
      ];

      test('probe examines Stage 4 production widgets', () {
        expect(widgetFiles, hasLength(10));
      });

      for (final relativePath in widgetFiles) {
        test('$relativePath exists without concrete data imports', () {
          final file = File('${appRoot.path}/$relativePath');
          expect(file.existsSync(), isTrue);
          final content = file.readAsStringSync();
          expect(content, isNot(contains('package:drift')));
          expect(content, isNot(contains('dart:io')));
          expect(content, isNot(contains('drift_library_repository.dart')));
          expect(content, isNot(contains('library_database.dart')));
        });
      }
    });

    // === Compile time API contracts ===
    group('Compile-time API contracts', () {
      test('fake satisfies LibraryRepository interface', () {
        final LibraryRepository repository = _FakeLibraryRepository();
        expect(repository, isA<LibraryRepository>());
        expect(repository.watchSnapshot(), isA<Stream<LibrarySnapshot>>());
        expect(repository.getSnapshot(), isA<Future<LibrarySnapshot>>());
      });

      test('presentation contracts remain pure Dart values', () async {
        final repository = _FakeLibraryRepository();
        final controller = LibraryController(repository: repository);
        final filter = LibraryFilter();
        final state = LibraryState.loading(filter: filter);
        final visibleEntries = deriveVisibleEntries(
          const LibrarySnapshot.empty(),
          filter,
        );

        expect(controller.state, isA<LibraryState>());
        expect(controller.states, isA<Stream<LibraryState>>());
        expect(state.filter, filter);
        expect(visibleEntries, isEmpty);

        await controller.dispose();
      });
    });
  });
}
