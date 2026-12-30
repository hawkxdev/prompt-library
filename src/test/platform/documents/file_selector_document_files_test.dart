/// File-selector document boundary tests.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:prompt_library/src/library/presentation/library_document_files.dart';
import 'package:prompt_library/src/library/transfer/library_document.dart';
import 'package:prompt_library/src/platform/documents/file_selector_document_files.dart';

/// In-memory XFile that keeps the chosen file name.
final class _MemoryJsonFile extends XFile {
  _MemoryJsonFile(List<int> payload, String fileName)
    : _payload = payload,
      _fileName = fileName,
      super.fromData(Uint8List.fromList(payload));

  final List<int> _payload;
  final String _fileName;

  @override
  String get name => _fileName;

  @override
  Stream<Uint8List> openRead([int? start, int? end]) {
    return Stream<Uint8List>.value(Uint8List.fromList(_payload));
  }
}

/// XFile whose reported length differs from its streamed payload.
final class _LyingLengthFile extends XFile {
  _LyingLengthFile(this.payload) : super.fromData(Uint8List.fromList(payload));

  final List<int> payload;

  @override
  Future<int> length() async => 4;

  @override
  Stream<Uint8List> openRead([int? start, int? end]) {
    return Stream<Uint8List>.value(Uint8List.fromList(payload));
  }
}

/// XFile whose read fails after a successful length probe.
final class _BrokenReadFile extends XFile {
  _BrokenReadFile([this.failure = const FileSystemException('read failed')])
    : super.fromData(Uint8List.fromList([1, 2, 3]));

  final Object failure;

  @override
  Future<int> length() async => 3;

  @override
  Stream<Uint8List> openRead([int? start, int? end]) {
    return Stream<Uint8List>.error(failure);
  }
}

void main() {
  group('FileSelectorDocumentFiles pickDocument', () {
    test('returns picked name and immutable bytes for a chosen file', () async {
      final payload = utf8.encode('{"a":1}');
      final files = FileSelectorDocumentFiles(
        pickFile: () async => _MemoryJsonFile(payload, 'library.json'),
      );

      final result = await files.pickDocument();

      expect(result, isA<DocumentPicked>());
      final picked = result as DocumentPicked;
      expect(picked.fileName, 'library.json');
      expect(picked.bytes, payload);
      expect(() => picked.bytes[0] = 0, throwsA(isA<UnsupportedError>()));
    });

    test('returns cancelled when the picker is dismissed', () async {
      final files = FileSelectorDocumentFiles(pickFile: () async => null);

      final result = await files.pickDocument();

      expect(result, isA<DocumentPickCancelled>());
    });

    test('rejects an oversized file before reading it', () async {
      final files = FileSelectorDocumentFiles(
        limits: DocumentLimits(maxBytes: 8),
        pickFile: () async => XFile.fromData(
          Uint8List.fromList(List<int>.filled(32, 65)),
          name: 'big.json',
        ),
      );

      final result = await files.pickDocument();

      expect(
        result,
        isA<DocumentPickFailure>().having(
          (failure) => failure.code,
          'code',
          DocumentFileFailureCode.limitExceeded,
        ),
      );
    });

    test('rejects growth between the length probe and the read', () async {
      final files = FileSelectorDocumentFiles(
        limits: DocumentLimits(maxBytes: 8),
        pickFile: () async => _LyingLengthFile(List<int>.filled(32, 66)),
      );

      final result = await files.pickDocument();

      expect(
        result,
        isA<DocumentPickFailure>().having(
          (failure) => failure.code,
          'code',
          DocumentFileFailureCode.limitExceeded,
        ),
      );
    });

    test('maps a failed read to a typed failure', () async {
      final files = FileSelectorDocumentFiles(
        pickFile: () async => _BrokenReadFile(),
      );

      final result = await files.pickDocument();

      expect(
        result,
        isA<DocumentPickFailure>().having(
          (failure) => failure.code,
          'code',
          DocumentFileFailureCode.readFailed,
        ),
      );
    });

    test('maps missing platform support to unavailable', () async {
      final files = FileSelectorDocumentFiles(
        pickFile: () => throw MissingPluginException(),
      );

      final result = await files.pickDocument();

      expect(result, isA<DocumentPickUnavailable>());
    });

    test('unexpected picker errors retain their identity', () async {
      final error = StateError('picker bug');
      final files = FileSelectorDocumentFiles(pickFile: () => throw error);
      await expectLater(files.pickDocument(), throwsA(same(error)));
    });

    test('unexpected streamed errors retain their identity', () async {
      final error = StateError('stream bug');
      final files = FileSelectorDocumentFiles(
        pickFile: () async => _BrokenReadFile(error),
      );
      await expectLater(files.pickDocument(), throwsA(same(error)));
    });

    test('expected platform errors are typed read failures', () async {
      final files = FileSelectorDocumentFiles(
        pickFile: () => throw PlatformException(code: 'read_failed'),
      );
      expect(await files.pickDocument(), isA<DocumentPickFailure>());
    });
  });

  group('FileSelectorDocumentFiles pickDirectory', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('selector-dir-');
    });

    tearDown(() {
      if (root.existsSync()) {
        root.deleteSync(recursive: true);
      }
    });

    test('scans Markdown files skipping hidden entries and symlinks', () async {
      Directory(p.join(root.path, 'Coding', 'Sub')).createSync(recursive: true);
      Directory(p.join(root.path, '.git')).createSync(recursive: true);
      File(p.join(root.path, 'root.md')).writeAsStringSync('Root body');
      File(p.join(root.path, 'Coding', 'prompt.MD')).writeAsStringSync('Upper');
      File(p.join(root.path, 'Coding', 'Sub', 'note.md'))
          .writeAsStringSync('Nested');
      File(p.join(root.path, 'Coding', 'notes.txt')).writeAsStringSync('skip');
      File(p.join(root.path, '.DS_Store')).writeAsStringSync('skip');
      File(p.join(root.path, '.hidden.md')).writeAsStringSync('skip');
      File(p.join(root.path, '.git', 'config.md')).writeAsStringSync('skip');
      Link(p.join(root.path, 'linked.md'))
          .createSync(p.join(root.path, 'root.md'));
      Link(p.join(root.path, 'linked-dir'))
          .createSync(p.join(root.path, 'Coding'));

      final files = FileSelectorDocumentFiles(
        pickDirectoryPath: () async => root.path,
      );
      final result = await files.pickDirectory();

      expect(result, isA<DirectoryPicked>());
      final scanned = (result as DirectoryPicked).directory;
      expect(scanned.rootName, p.basename(root.path));
      expect(scanned.markdownFiles.map((file) => file.relativePath).toList(), [
        'Coding/Sub/note.md',
        'Coding/prompt.MD',
        'root.md',
      ]);
      expect(
        scanned.markdownFiles.map((file) => utf8.decode(file.bytes)).toSet(),
        {'Root body', 'Upper', 'Nested'},
      );
      expect(scanned.ignoredNonMarkdownCount, 1);
    });

    test('returns cancelled when the directory picker is dismissed', () async {
      final files = FileSelectorDocumentFiles(
        pickDirectoryPath: () async => null,
      );

      expect(await files.pickDirectory(), isA<DirectoryPickCancelled>());
    });

    test('maps unsupported platform outcomes to unavailable', () async {
      for (final error in [
        MissingPluginException(),
        UnimplementedError(),
        PlatformException(code: 'unimplemented'),
      ]) {
        final files = FileSelectorDocumentFiles(
          pickDirectoryPath: () => Future<String?>.error(error),
        );
        expect(
          await files.pickDirectory(),
          isA<DirectoryPickUnavailable>(),
          reason: '$error',
        );
      }
    });

    test('maps picker and scan failures to typed read failures', () async {
      final platformFailure = FileSelectorDocumentFiles(
        pickDirectoryPath: () =>
            Future<String?>.error(PlatformException(code: 'read_failed')),
      );
      expect(
        await platformFailure.pickDirectory(),
        const DirectoryPickFailure(code: DocumentFileFailureCode.readFailed),
      );

      final ioFailure = FileSelectorDocumentFiles(
        pickDirectoryPath: () async =>
            throw const FileSystemException('cannot pick'),
      );
      expect(
        await ioFailure.pickDirectory(),
        const DirectoryPickFailure(code: DocumentFileFailureCode.readFailed),
      );

      final missing = FileSelectorDocumentFiles(
        pickDirectoryPath: () async => p.join(root.path, 'missing'),
      );
      expect(
        await missing.pickDirectory(),
        const DirectoryPickFailure(code: DocumentFileFailureCode.readFailed),
      );
    });

    test('enforces one total byte budget across Markdown files', () async {
      File(p.join(root.path, 'a.md')).writeAsStringSync('123456');
      File(p.join(root.path, 'b.md')).writeAsStringSync('123456');
      File(p.join(root.path, 'ignored.bin'))
          .writeAsStringSync(List.filled(100, 'x').join());

      final tooSmall = FileSelectorDocumentFiles(
        limits: DocumentLimits(maxBytes: 10),
        pickDirectoryPath: () async => root.path,
      );
      expect(
        await tooSmall.pickDirectory(),
        const DirectoryPickFailure(code: DocumentFileFailureCode.limitExceeded),
      );

      final exact = FileSelectorDocumentFiles(
        limits: DocumentLimits(maxBytes: 12),
        pickDirectoryPath: () async => root.path,
      );
      final result = await exact.pickDirectory();
      expect(result, isA<DirectoryPicked>());
      final scanned = (result as DirectoryPicked).directory;
      expect(scanned.markdownFiles, hasLength(2));
      expect(scanned.ignoredNonMarkdownCount, 1);
    });

    test(
      'returns an empty scanned directory when no Markdown exists',
      () async {
        File(p.join(root.path, 'notes.txt')).writeAsStringSync('ignored');
        final files = FileSelectorDocumentFiles(
          pickDirectoryPath: () async => root.path,
        );

        final result = await files.pickDirectory();

        final scanned = (result as DirectoryPicked).directory;
        expect(scanned.markdownFiles, isEmpty);
        expect(scanned.ignoredNonMarkdownCount, 1);
      },
    );

    test('unexpected picker errors retain their identity', () async {
      final error = StateError('picker bug');
      final files = FileSelectorDocumentFiles(
        pickDirectoryPath: () => Future<String?>.error(error),
      );
      await expectLater(files.pickDirectory(), throwsA(same(error)));
    });
  });

  group('FileSelectorDocumentFiles exportDocument', () {
    test('delegates to the native export client', () async {
      var calls = 0;
      DocumentExportKind? seenKind;
      String? seenName;
      Uint8List? seenBytes;
      final files = FileSelectorDocumentFiles(
        exportClient:
            ({required kind, required suggestedName, required bytes}) {
              calls += 1;
              seenKind = kind;
              seenName = suggestedName;
              seenBytes = bytes;
              return Future<DocumentExportResult>.value(
                const DocumentSaved(path: '/tmp/library.json'),
              );
            },
      );

      final result = await files.exportDocument(
        kind: DocumentExportKind.markdown,
        suggestedName: 'library.md',
        bytes: Uint8List.fromList([1, 2, 3]),
      );

      expect(calls, 1);
      expect(seenKind, DocumentExportKind.markdown);
      expect(seenName, 'library.md');
      expect(seenBytes, Uint8List.fromList([1, 2, 3]));
      expect(result, const DocumentSaved(path: '/tmp/library.json'));
    });

    test('returns unavailable without an export client', () async {
      final files = FileSelectorDocumentFiles();

      final result = await files.exportDocument(
        kind: DocumentExportKind.json,
        suggestedName: 'library.json',
        bytes: Uint8List(0),
      );

      expect(result, isA<DocumentExportUnavailable>());
    });
  });
}
