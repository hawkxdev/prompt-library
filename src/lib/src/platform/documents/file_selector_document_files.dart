/// File-selector backed document boundary.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../library/presentation/library_document_files.dart';
import '../../library/transfer/library_document.dart';
import '../../library/transfer/markdown_directory_import.dart';

/// Picks one input file through the system file selector.
typedef DocumentFilePicker = Future<XFile?> Function();

/// Picks one input directory through the system file selector.
typedef DirectoryPathPicker = Future<String?> Function();

/// Exports prepared bytes through the native client.
typedef NativeDocumentExporter = Future<DocumentExportResult> Function({
  required DocumentExportKind kind,
  required String suggestedName,
  required Uint8List bytes,
});

/// File-selector implementation of the document boundary.
final class FileSelectorDocumentFiles implements LibraryDocumentFiles {
  /// Native export client; null keeps the export unavailable.
  final NativeDocumentExporter? exportClient;

  /// Creates the boundary with optional seams for tests.
  FileSelectorDocumentFiles({
    DocumentLimits? limits,
    DocumentFilePicker? pickFile,
    DirectoryPathPicker? pickDirectoryPath,
    this.exportClient,
  }) : _limits = limits ?? DocumentLimits(),
       _pickFile = pickFile ?? _openWithFileSelector,
       _pickDirectoryPath = pickDirectoryPath ?? _openDirectoryWithFileSelector;

  final DocumentLimits _limits;
  final DocumentFilePicker _pickFile;
  final DirectoryPathPicker _pickDirectoryPath;

  static Future<XFile?> _openWithFileSelector() {
    const group = XTypeGroup(
      label: 'JSON document',
      extensions: <String>['json'],
      mimeTypes: <String>['application/json'],
      uniformTypeIdentifiers: <String>['public.json'],
    );
    return openFile(acceptedTypeGroups: <XTypeGroup>[group]);
  }

  static Future<String?> _openDirectoryWithFileSelector() {
    return getDirectoryPath();
  }

  @override
  Future<DocumentPickResult> pickDocument() async {
    final XFile? file;
    try {
      file = await _pickFile();
    } on MissingPluginException {
      return const DocumentPickUnavailable();
    } on PlatformException {
      return const DocumentPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    } on IOException {
      return const DocumentPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    }
    if (file == null) {
      return const DocumentPickCancelled();
    }
    return _readBounded(file);
  }

  @override
  Future<DirectoryPickResult> pickDirectory() async {
    final String? path;
    try {
      path = await _pickDirectoryPath();
    } on MissingPluginException {
      return const DirectoryPickUnavailable();
    } on UnimplementedError {
      return const DirectoryPickUnavailable();
    } on UnsupportedError {
      return const DirectoryPickUnavailable();
    } on PlatformException catch (error) {
      if (error.code == 'unimplemented') {
        return const DirectoryPickUnavailable();
      }
      return const DirectoryPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    } on IOException {
      return const DirectoryPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    }
    if (path == null) {
      return const DirectoryPickCancelled();
    }
    return _scanDirectory(path);
  }

  Future<DirectoryPickResult> _scanDirectory(String rootPath) async {
    try {
      final root = Directory(rootPath);
      final markdownFiles = <ScannedDirectoryFile>[];
      var ignoredNonMarkdown = 0;
      var totalBytes = 0;

      Future<void> visit(Directory directory, String relativePrefix) async {
        final entities = await directory.list(followLinks: false).toList();
        entities.sort(
          (first, second) =>
              p.basename(first.path).compareTo(p.basename(second.path)),
        );
        for (final entity in entities) {
          final name = p.basename(entity.path);
          if (name.startsWith('.')) {
            continue;
          }
          if (entity is Link) {
            continue;
          }
          final relativePath = relativePrefix.isEmpty
              ? name
              : '$relativePrefix/$name';
          if (entity is Directory) {
            await visit(entity, relativePath);
            continue;
          }
          if (entity is! File) {
            continue;
          }
          if (!name.toLowerCase().endsWith('.md')) {
            ignoredNonMarkdown++;
            continue;
          }
          final remaining = _limits.maxBytes - totalBytes;
          final bytes = await _readFileWithin(entity, remaining);
          totalBytes += bytes.length;
          markdownFiles.add(
            ScannedDirectoryFile(relativePath: relativePath, bytes: bytes),
          );
        }
      }

      await visit(root, '');
      final rootName = _rootName(rootPath);
      return DirectoryPicked(
        directory: ScannedDirectory(
          rootName: rootName,
          markdownFiles: markdownFiles,
          ignoredNonMarkdownCount: ignoredNonMarkdown,
        ),
      );
    } on DocumentFailure catch (failure) {
      if (failure.code == DocumentFailureCode.limitExceeded) {
        return const DirectoryPickFailure(
          code: DocumentFileFailureCode.limitExceeded,
        );
      }
      return const DirectoryPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    } on PlatformException {
      return const DirectoryPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    } on IOException {
      return const DirectoryPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    }
  }

  static String _rootName(String path) {
    final normalized = p.normalize(path);
    final name = p.basename(normalized);
    return name.isEmpty ? path : name;
  }

  Future<Uint8List> _readFileWithin(File file, int maxBytes) async {
    final length = await file.length();
    if (length > maxBytes) {
      throw const DocumentFailure(DocumentFailureCode.limitExceeded);
    }
    if (length == 0) {
      return Uint8List(0);
    }
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in file.openRead()) {
      total += chunk.length;
      if (total > maxBytes) {
        throw const DocumentFailure(DocumentFailureCode.limitExceeded);
      }
      builder.add(chunk);
    }
    return Uint8List.fromList(builder.takeBytes());
  }

  Future<DocumentPickResult> _readBounded(XFile file) async {
    try {
      final length = await file.length();
      if (length > _limits.maxBytes) {
        return const DocumentPickFailure(
          code: DocumentFileFailureCode.limitExceeded,
        );
      }
      final sink = DocumentByteSink(_limits);
      await for (final chunk in file.openRead()) {
        sink.add(chunk);
      }
      return DocumentPicked(fileName: file.name, bytes: sink.takeBytes());
    } on DocumentFailure catch (failure) {
      if (failure.code != DocumentFailureCode.limitExceeded) rethrow;
      return const DocumentPickFailure(
        code: DocumentFileFailureCode.limitExceeded,
      );
    } on PlatformException {
      return const DocumentPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    } on IOException {
      return const DocumentPickFailure(
        code: DocumentFileFailureCode.readFailed,
      );
    }
  }

  @override
  Future<DocumentExportResult> exportDocument({
    required DocumentExportKind kind,
    required String suggestedName,
    required Uint8List bytes,
  }) {
    final export = exportClient;
    if (export == null) {
      return Future.value(const DocumentExportUnavailable());
    }
    return export(kind: kind, suggestedName: suggestedName, bytes: bytes);
  }
}
