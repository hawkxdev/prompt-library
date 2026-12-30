/// Document boundary outcome contracts.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:prompt_library/src/library/presentation/library_document_files.dart';
import 'package:prompt_library/src/library/transfer/markdown_directory_import.dart';

void main() {
  group('DocumentPickResult outcomes', () {
    test(
      'every pick outcome carries its payload and stays distinguishable',
      () {
        final outcomes = <DocumentPickResult>[
          DocumentPicked(fileName: 'a.json', bytes: Uint8List(0)),
          const DocumentPickCancelled(),
          const DocumentPickUnavailable(),
          const DocumentPickFailure(code: DocumentFileFailureCode.readFailed),
        ];

        final labels = outcomes.map((outcome) {
          return switch (outcome) {
            DocumentPicked(:final fileName) => 'picked:$fileName',
            DocumentPickCancelled() => 'cancelled',
            DocumentPickUnavailable() => 'unavailable',
            DocumentPickFailure(:final code) => 'failure:${code.name}',
          };
        }).toList();

        expect(labels, [
          'picked:a.json',
          'cancelled',
          'unavailable',
          'failure:readFailed',
        ]);
      },
    );
  });

  group('DirectoryPickResult outcomes', () {
    test(
      'every directory outcome carries its payload and stays distinguishable',
      () {
        final outcomes = <DirectoryPickResult>[
          DirectoryPicked(
            directory: ScannedDirectory(
              rootName: 'Prompts',
              markdownFiles: [
                ScannedDirectoryFile(
                  relativePath: 'a.md',
                  bytes: Uint8List.fromList([1]),
                ),
              ],
              ignoredNonMarkdownCount: 2,
            ),
          ),
          const DirectoryPickCancelled(),
          const DirectoryPickUnavailable(),
          const DirectoryPickFailure(
            code: DocumentFileFailureCode.limitExceeded,
          ),
        ];

        final labels = outcomes.map((outcome) {
          return switch (outcome) {
            DirectoryPicked(:final directory) =>
              'picked:${directory.rootName}:${directory.markdownFiles.length}',
            DirectoryPickCancelled() => 'cancelled',
            DirectoryPickUnavailable() => 'unavailable',
            DirectoryPickFailure(:final code) => 'failure:${code.name}',
          };
        }).toList();

        expect(labels, [
          'picked:Prompts:1',
          'cancelled',
          'unavailable',
          'failure:limitExceeded',
        ]);
        expect(
          outcomes[0],
          DirectoryPicked(
            directory: ScannedDirectory(
              rootName: 'Prompts',
              markdownFiles: [
                ScannedDirectoryFile(
                  relativePath: 'a.md',
                  bytes: Uint8List.fromList([1]),
                ),
              ],
              ignoredNonMarkdownCount: 2,
            ),
          ),
        );
        expect(outcomes[0], isNot(outcomes[1]));
      },
    );
  });

  group('DocumentExportResult outcomes', () {
    test(
      'every export outcome carries its payload and stays distinguishable',
      () {
        final outcomes = <DocumentExportResult>[
          const DocumentSaved(path: '/tmp/library.json'),
          const DocumentExportCancelled(),
          const DocumentExportUnavailable(),
          const DocumentExportFailure(
            code: DocumentFileFailureCode.verifyFailed,
          ),
        ];

        final labels = outcomes.map((outcome) {
          return switch (outcome) {
            DocumentSaved(:final path) => 'saved:$path',
            DocumentExportCancelled() => 'cancelled',
            DocumentExportUnavailable() => 'unavailable',
            DocumentExportFailure(:final code) => 'failure:${code.name}',
          };
        }).toList();

        expect(labels, [
          'saved:/tmp/library.json',
          'cancelled',
          'unavailable',
          'failure:verifyFailed',
        ]);
      },
    );

    test('failure codes cover every channel outcome source', () {
      expect(DocumentFileFailureCode.values.length, 7);
    });
  });
}
