/// Markdown directory import parser and plan tests.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:prompt_library/src/library/models/library_snapshot.dart';
import 'package:prompt_library/src/library/transfer/library_document.dart';
import 'package:prompt_library/src/library/transfer/markdown_directory_import.dart';

import '../../support/library_test_support.dart';

void main() {
  Uint8List utf8Bytes(String value) => Uint8List.fromList(utf8.encode(value));

  ScannedDirectory directory(
    List<({String path, String content})> files, {
    String rootName = 'Prompts',
    int ignored = 0,
    List<ScannedDirectoryFile> extra = const [],
  }) {
    return ScannedDirectory(
      rootName: rootName,
      ignoredNonMarkdownCount: ignored,
      markdownFiles: [
        for (final file in files)
          ScannedDirectoryFile(
            relativePath: file.path,
            bytes: utf8Bytes(file.content),
          ),
        ...extra,
      ],
    );
  }

  DirectoryImportPlan buildPlan(
    ScannedDirectory scanned, {
    LibrarySnapshot expected = const LibrarySnapshot.empty(),
    DocumentLimits? limits,
    DateTime? importedAt,
  }) {
    var nextId = 0;
    return MarkdownDirectoryImporter(limits: limits).build(
      directory: scanned,
      expectedSnapshot: expected,
      importedAt: importedAt ?? DateTime.utc(2026, 9, 1, 12, 0, 0, 500),
      generateId: () => 'id-${++nextId}',
    );
  }

  group('MarkdownDirectoryImporter metadata', () {
    test('imports inline tags, quoted title and exact body placeholders', () {
      final plan = buildPlan(
        directory([
          (
            path: 'Coding/review.md',
            content:
                '---\r\n'
                'title: "  Review Checklist  "\r\n'
                "Tags: ['Work', \"Team | QA\", work]\r\n"
                '---\r\n'
                'Line one\r\n{{literal}}  \r\n',
          ),
        ]),
      );

      expect(plan.hasValidEntries, isTrue);
      expect(plan.entriesToImport, 1);
      expect(plan.categoriesToImport, 1);
      expect(plan.tagsToImport, 2);
      final entry = plan.incomingSnapshot.entries.single;
      expect(entry.title, 'Review Checklist');
      expect(entry.body, 'Line one\r\n{{literal}}  \r\n');
      expect(plan.sourceKeys[entry.id], 'Coding/review.md');
      final category = plan.incomingSnapshot.categories.single;
      expect(category.name, 'Coding');
      expect(category.normalizedName, 'coding');
      expect(category.sortOrder, 0);
      expect(entry.categoryId, category.id);
      final tags = plan.incomingSnapshot.tags;
      expect(tags.map((tag) => tag.name).toSet(), {'Work', 'Team | QA'});
      expect(entry.tagIds, hasLength(2));
      expect(entry.createdAt, DateTime.utc(2026, 9, 1, 12));
      expect(entry.updatedAt, DateTime.utc(2026, 9, 1, 12));
      expect(entry.lastCopiedAt, isNull);
    });

    test('imports multiline tags and deduplicates categories and tags', () {
      final plan = buildPlan(
        directory([
          (
            path: 'Coding/one.md',
            content:
                '---\n'
                'Title: One\n'
                'Tags:\n'
                '- Alpha\n'
                "- 'Beta'\n"
                '- alpha\n'
                '- ""\n'
                '---\n'
                'Body one\n',
          ),
          (
            path: 'coding/two.md',
            content:
                '---\n'
                'title: Two\n'
                'tags: [beta, Gamma]\n'
                'ignored: value\n'
                '---\n'
                'Body two\n',
          ),
        ]),
      );

      expect(plan.incomingSnapshot.entries, hasLength(2));
      expect(plan.categoriesToImport, 1);
      final category = plan.incomingSnapshot.categories.single;
      expect(category.name, 'Coding');
      final tags = plan.incomingSnapshot.tags;
      expect(tags.map((tag) => tag.normalizedName).toSet(), {
        'alpha',
        'beta',
        'gamma',
      });
      expect(tags, hasLength(3));
      final entriesByPath = {
        for (final entry in plan.incomingSnapshot.entries)
          plan.sourceKeys[entry.id]: entry,
      };
      expect(entriesByPath['Coding/one.md']!.tagIds, hasLength(2));
      expect(entriesByPath['coding/two.md']!.tagIds, hasLength(2));
      expect(entriesByPath['Coding/one.md']!.categoryId, category.id);
      expect(entriesByPath['coding/two.md']!.categoryId, category.id);
    });

    test('uses filename stem when frontmatter or title is absent', () {
      final plan = buildPlan(
        directory([
          (path: 'Root Note.md', content: 'Plain body\n'),
          (path: 'Coding/nested.md', content: '---\ntitle: "  "\n---\nBody'),
          (path: 'Coding/no-close.md', content: '---\nTitle: X\nBody'),
        ]),
      );

      expect(plan.diagnostics, isEmpty);
      final entriesByPath = {
        for (final entry in plan.incomingSnapshot.entries)
          plan.sourceKeys[entry.id]: entry,
      };
      expect(entriesByPath['Root Note.md']!.title, 'Root Note');
      expect(entriesByPath['Root Note.md']!.categoryId, isNull);
      expect(entriesByPath['Root Note.md']!.body, 'Plain body\n');
      expect(entriesByPath['Coding/nested.md']!.title, 'nested');
      expect(entriesByPath['Coding/nested.md']!.body, 'Body');
      expect(entriesByPath['Coding/no-close.md']!.title, 'no-close');
      expect(entriesByPath['Coding/no-close.md']!.body, '---\nTitle: X\nBody');
      expect(plan.categoriesToImport, 1);
    });

    test('strips leading UTF-8 BOM and preserves CRLF body exactly', () {
      final withBom = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8Bytes('---\r\nTitle: Windows\r\n---\r\nFirst\r\n\r\nLast\r\n'),
      ]);
      final plan = buildPlan(
        ScannedDirectory(
          rootName: 'Prompts',
          markdownFiles: [
            ScannedDirectoryFile(relativePath: 'win.md', bytes: withBom),
          ],
        ),
      );

      final entry = plan.incomingSnapshot.entries.single;
      expect(entry.title, 'Windows');
      expect(entry.body, 'First\r\n\r\nLast\r\n');
    });

    test('handles nested directories and source keys', () {
      final plan = buildPlan(
        directory([
          (path: 'root.md', content: 'Root'),
          (path: 'Top/Sub/deep.md', content: 'Deep'),
          (path: 'Top/second.md', content: 'Second'),
        ]),
      );

      final paths = {
        for (final entry in plan.incomingSnapshot.entries)
          plan.sourceKeys[entry.id]: entry,
      };
      expect(paths.keys.toSet(), {
        'root.md',
        'Top/Sub/deep.md',
        'Top/second.md',
      });
      expect(paths['Top/Sub/deep.md']!.categoryId, isNotNull);
      expect(
        paths['Top/Sub/deep.md']!.categoryId,
        paths['Top/second.md']!.categoryId,
      );
      expect(paths['root.md']!.categoryId, isNull);
    });

    test(
      'reports skipped invalid UTF-8, empty body and empty title diagnostics',
      () {
        final invalidUtf8 = Uint8List.fromList([0xFF, 0xFE, 0x00]);
        final plan = buildPlan(
          ScannedDirectory(
            rootName: 'Prompts',
            ignoredNonMarkdownCount: 3,
            markdownFiles: [
              ScannedDirectoryFile(
                relativePath: 'Coding/bad.md',
                bytes: invalidUtf8,
              ),
              ScannedDirectoryFile(
                relativePath: 'Coding/empty.md',
                bytes: utf8Bytes('---\nTitle: Hidden\n---\n   \n'),
              ),
              ScannedDirectoryFile(
                relativePath: 'Coding/valid.md',
                bytes: utf8Bytes('Valid body'),
              ),
            ],
          ),
        );

        expect(plan.hasValidEntries, isTrue);
        expect(plan.entriesToImport, 1);
        expect(plan.ignoredNonMarkdownCount, 3);
        expect(plan.diagnostics, [
          const DirectoryImportDiagnostic(
            relativePath: 'Coding/bad.md',
            code: DirectoryImportSkipCode.invalidUtf8,
          ),
          const DirectoryImportDiagnostic(
            relativePath: 'Coding/empty.md',
            code: DirectoryImportSkipCode.emptyBody,
          ),
        ]);
        expect(plan.incomingSnapshot.categories.single.name, 'Coding');
        final entry = plan.incomingSnapshot.entries.single;
        expect(entry.title, 'valid');
        expect(entry.body, 'Valid body');
      },
    );

    test('refuses replacement when no valid entries are found', () {
      final plan = buildPlan(
        directory([
          (path: 'Coding/empty.md', content: '---\nTitle: X\n---\n\n\t\n'),
        ]),
      );

      expect(plan.hasValidEntries, isFalse);
      expect(plan.canReplace, isFalse);
      expect(plan.entriesToImport, 0);
      expect(plan.incomingSnapshot.entries, isEmpty);
      expect(plan.incomingSnapshot.categories, isEmpty);
      expect(plan.incomingSnapshot.tags, isEmpty);
      expect(plan.diagnostics.single.code, DirectoryImportSkipCode.emptyBody);
    });

    test('records deletion and import counts from both snapshots', () {
      final expected = LibrarySnapshot(
        entries: [testEntry('e1'), testEntry('e2')],
        categories: [testCategory('c1', 'Old')],
        tags: [testTag('t1', 'OldTag')],
      );
      final downloaded = buildPlan(
        directory([(path: 'New/one.md', content: 'Body')]),
        expected: expected,
      );

      expect(downloaded.expectedSnapshot, expected);
      expect(downloaded.entriesToDelete, 2);
      expect(downloaded.categoriesToDelete, 1);
      expect(downloaded.tagsToDelete, 1);
      expect(downloaded.entriesToImport, 1);
      expect(downloaded.categoriesToImport, 1);
      expect(downloaded.tagsToImport, 0);
    });

    test('enforces DocumentLimits total byte budget and default size', () {
      final bytes = utf8Bytes('1234567890');
      expect(DocumentLimits().maxBytes, 32 * 1024 * 1024);
      expect(
        () => buildPlan(
          ScannedDirectory(
            rootName: 'Prompts',
            markdownFiles: [
              ScannedDirectoryFile(relativePath: 'a.md', bytes: bytes),
              ScannedDirectoryFile(
                relativePath: 'b.md',
                bytes: utf8Bytes('abcdefghij'),
              ),
            ],
          ),
          limits: DocumentLimits(maxBytes: 19),
        ),
        throwsA(
          isA<DocumentFailure>().having(
            (failure) => failure.code,
            'code',
            DocumentFailureCode.limitExceeded,
          ),
        ),
      );
      final accepted = buildPlan(
        directory([(path: 'a.md', content: '1234567890')]),
        limits: DocumentLimits(maxBytes: 10),
      );
      expect(accepted.entriesToImport, 1);
    });

    test(
      'ignores indented nested keys and keeps commas inside quoted inline tags',
      () {
        final plan = buildPlan(
          directory([
            (
              path: 'Coding/edge.md',
              content:
                  '---\n'
                  'Title: Top Title\n'
                  'meta:\n'
                  '  title: Nested Title\n'
                  'Tags: ["Alpha, Beta", \'Gamma, Delta\', Simple]\n'
                  '---\n'
                  'Body text\n',
            ),
          ]),
        );

        final entry = plan.incomingSnapshot.entries.single;
        expect(entry.title, 'Top Title');
        expect(plan.incomingSnapshot.tags.map((tag) => tag.name).toSet(), {
          'Alpha, Beta',
          'Gamma, Delta',
          'Simple',
        });
      },
    );

    test('exposes safe values and immutable collections', () {
      final plan = buildPlan(
        directory([(path: 'Coding/a.md', content: 'Body')]),
      );
      expect(() => plan.sourceKeys['x'] = 'y', throwsUnsupportedError);
      expect(
        () => plan.diagnostics.add(
          const DirectoryImportDiagnostic(
            relativePath: 'x',
            code: DirectoryImportSkipCode.invalidUtf8,
          ),
        ),
        throwsUnsupportedError,
      );
      expect(
        () => plan.incomingSnapshot.entries.single.tagIds.clear(),
        throwsUnsupportedError,
      );
    });
  });
}
