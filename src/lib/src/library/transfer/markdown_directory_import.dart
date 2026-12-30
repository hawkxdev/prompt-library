/// Markdown directory parsing and import planning.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../models/category.dart';
import '../models/entry.dart';
import '../models/library_snapshot.dart';
import '../models/library_usage.dart';
import '../models/normalization.dart';
import '../models/tag.dart';
import 'library_document.dart';

/// One decoded Markdown file with its normalized POSIX relative path.
final class ScannedDirectoryFile {
  /// Freezes immutable file bytes.
  ScannedDirectoryFile({required this.relativePath, required Uint8List bytes})
    : bytes = Uint8List.fromList(bytes).asUnmodifiableView();

  /// Normalized POSIX path relative to the selected directory root.
  final String relativePath;

  /// Immutable Markdown file bytes.
  final Uint8List bytes;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScannedDirectoryFile &&
          other.relativePath == relativePath &&
          _bytesEqual(other.bytes, bytes));

  @override
  int get hashCode => Object.hash(relativePath, Object.hashAll(bytes));
}

/// Scanned directory data supplied by the platform boundary.
final class ScannedDirectory {
  /// Freezes scanned files sorted by relative path.
  ScannedDirectory({
    required this.rootName,
    Iterable<ScannedDirectoryFile> markdownFiles = const [],
    this.ignoredNonMarkdownCount = 0,
  }) : markdownFiles = List.unmodifiable(
         markdownFiles.toList()
           ..sort((a, b) => a.relativePath.compareTo(b.relativePath)),
       ) {
    if (ignoredNonMarkdownCount < 0) {
      throw ArgumentError.value(
        ignoredNonMarkdownCount,
        'ignoredNonMarkdownCount',
      );
    }
  }

  /// Selected directory name shown in previews.
  final String rootName;

  /// Sorted Markdown files.
  final List<ScannedDirectoryFile> markdownFiles;

  /// Count of skipped non-Markdown files outside hidden entries.
  final int ignoredNonMarkdownCount;

  /// Total Markdown byte count.
  int get totalBytes =>
      markdownFiles.fold(0, (sum, file) => sum + file.bytes.length);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScannedDirectory &&
          other.rootName == rootName &&
          other.ignoredNonMarkdownCount == ignoredNonMarkdownCount &&
          _listEquals(other.markdownFiles, markdownFiles));

  @override
  int get hashCode => Object.hash(
    rootName,
    ignoredNonMarkdownCount,
    Object.hashAll(markdownFiles),
  );
}

/// Reason a Markdown file was skipped during directory import.
enum DirectoryImportSkipCode {
  /// File bytes are not valid UTF-8.
  invalidUtf8,

  /// Body text is empty or whitespace only.
  emptyBody,

  /// Neither explicit title nor filename stem provides a title.
  emptyTitle,

  /// Relative path is not a safe POSIX relative path.
  invalidPath,
}

/// Content-free skipped file diagnostic.
final class DirectoryImportDiagnostic {
  /// Creates safe diagnostic.
  const DirectoryImportDiagnostic({
    required this.relativePath,
    required this.code,
  });

  /// Relative path of the skipped file.
  final String relativePath;

  /// Stable skip reason.
  final DirectoryImportSkipCode code;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DirectoryImportDiagnostic &&
          other.relativePath == relativePath &&
          other.code == code);

  @override
  int get hashCode => Object.hash(relativePath, code);

  @override
  String toString() => 'DirectoryImportDiagnostic($relativePath, ${code.name})';
}

/// Immutable preview plan for full directory replacement.
final class DirectoryImportPlan {
  /// Freezes complete plan values.
  DirectoryImportPlan._({
    required this.expectedSnapshot,
    required this.incomingSnapshot,
    required Map<String, String> sourceKeys,
    required this.folderName,
    required this.entriesToDelete,
    required this.categoriesToDelete,
    required this.tagsToDelete,
    required this.entriesToImport,
    required this.categoriesToImport,
    required this.tagsToImport,
    required Iterable<DirectoryImportDiagnostic> diagnostics,
    required this.ignoredNonMarkdownCount,
  }) : sourceKeys = Map.unmodifiable(sourceKeys),
       diagnostics = List.unmodifiable(diagnostics);

  /// Snapshot captured before preview.
  final LibrarySnapshot expectedSnapshot;

  /// Valid incoming library replacement.
  final LibrarySnapshot incomingSnapshot;

  /// Entry identifier to normalized POSIX relative source path.
  final Map<String, String> sourceKeys;

  /// Selected directory name.
  final String folderName;

  /// Existing entries replaced by the import.
  final int entriesToDelete;

  /// Existing categories replaced by the import.
  final int categoriesToDelete;

  /// Existing tags replaced by the import.
  final int tagsToDelete;

  /// Valid entries in the incoming snapshot.
  final int entriesToImport;

  /// Deduplicated incoming categories.
  final int categoriesToImport;

  /// Deduplicated incoming tags.
  final int tagsToImport;

  /// Skipped invalid Markdown files with content-free diagnostics.
  final List<DirectoryImportDiagnostic> diagnostics;

  /// Non-Markdown files ignored by the scanner.
  final int ignoredNonMarkdownCount;

  /// Whether the plan contains at least one valid entry.
  bool get hasValidEntries => incomingSnapshot.entries.isNotEmpty;

  /// Replacement is refused when no valid entry was found.
  bool get canReplace => hasValidEntries;
}

/// Parses scanned Markdown files into a complete replacement plan.
final class MarkdownDirectoryImporter {
  /// Creates bounded importer.
  MarkdownDirectoryImporter({DocumentLimits? limits})
    : limits = limits ?? DocumentLimits();

  /// Resource limits applied before decoding.
  final DocumentLimits limits;

  /// Builds a pure preview plan without performing writes.
  DirectoryImportPlan build({
    required ScannedDirectory directory,
    required LibrarySnapshot expectedSnapshot,
    required DateTime importedAt,
    required String Function() generateId,
  }) {
    if (directory.totalBytes > limits.maxBytes) {
      throw const DocumentFailure(DocumentFailureCode.limitExceeded);
    }
    validateLibrarySnapshot(expectedSnapshot);
    final timestamp = truncateUsageTimestamp(importedAt);

    final categoriesByNormalized = <String, _CategoryDraft>{};
    final tagsByNormalized = <String, _TagDraft>{};
    final entries = <Entry>[];
    final sourceKeys = <String, String>{};
    final diagnostics = <DirectoryImportDiagnostic>[];

    for (final file in directory.markdownFiles) {
      final rawPath = file.relativePath;
      final normalizedPath = _normalizePosixPath(rawPath);
      if (normalizedPath == null) {
        diagnostics.add(
          DirectoryImportDiagnostic(
            relativePath: rawPath,
            code: DirectoryImportSkipCode.invalidPath,
          ),
        );
        continue;
      }
      final outcome = _parseFile(file.bytes);
      if (outcome is _ParseFailure) {
        diagnostics.add(
          DirectoryImportDiagnostic(
            relativePath: normalizedPath,
            code: outcome.code,
          ),
        );
        continue;
      }
      final markdown = (outcome as _ParseSuccess).markdown;
      {
        final segments = normalizedPath.split('/');
        final fileName = segments.last;
        final fallbackTitle = _fileStem(fileName).trim();
        final explicitTitle = markdown.title?.trim();
        final title = explicitTitle != null && explicitTitle.isNotEmpty
            ? explicitTitle
            : fallbackTitle;
        if (title.isEmpty) {
          diagnostics.add(
            DirectoryImportDiagnostic(
              relativePath: normalizedPath,
              code: DirectoryImportSkipCode.emptyTitle,
            ),
          );
          continue;
        }
        if (markdown.body.trim().isEmpty) {
          diagnostics.add(
            DirectoryImportDiagnostic(
              relativePath: normalizedPath,
              code: DirectoryImportSkipCode.emptyBody,
            ),
          );
          continue;
        }

        _CategoryDraft? category;
        if (segments.length > 1) {
          final categoryName = segments.first.trim();
          if (categoryName.isEmpty) {
            diagnostics.add(
              DirectoryImportDiagnostic(
                relativePath: normalizedPath,
                code: DirectoryImportSkipCode.invalidPath,
              ),
            );
            continue;
          }
          final normalizedCategory = normalizeMetadataName(categoryName);
          category = categoriesByNormalized.putIfAbsent(
            normalizedCategory,
            () => _CategoryDraft(
              id: generateId(),
              name: categoryName,
              normalizedName: normalizedCategory,
              sortOrder: categoriesByNormalized.length,
            ),
          );
        }

        final tagIds = <String>[];
        for (final rawTag in markdown.tags) {
          final tagName = rawTag.trim();
          final normalizedTag = normalizeMetadataName(tagName);
          if (normalizedTag.isEmpty) {
            continue;
          }
          final tag = tagsByNormalized.putIfAbsent(
            normalizedTag,
            () => _TagDraft(
              id: generateId(),
              name: tagName,
              normalizedName: normalizedTag,
            ),
          );
          if (!tagIds.contains(tag.id)) {
            tagIds.add(tag.id);
          }
        }

        final entryId = generateId();
        entries.add(
          Entry(
            id: entryId,
            title: title,
            body: markdown.body,
            categoryId: category?.id,
            tagIds: tagIds,
            createdAt: timestamp,
            updatedAt: timestamp,
          ),
        );
        sourceKeys[entryId] = normalizedPath;
      }
    }

    final incoming = LibrarySnapshot(
      entries: entries,
      categories: [
        for (final category in categoriesByNormalized.values)
          Category(
            id: category.id,
            name: category.name,
            normalizedName: category.normalizedName,
            sortOrder: category.sortOrder,
            createdAt: timestamp,
          ),
      ],
      tags: [
        for (final tag in tagsByNormalized.values)
          Tag(
            id: tag.id,
            name: tag.name,
            normalizedName: tag.normalizedName,
            createdAt: timestamp,
          ),
      ],
    );
    validateLibrarySnapshot(incoming);

    return DirectoryImportPlan._(
      expectedSnapshot: expectedSnapshot,
      incomingSnapshot: incoming,
      sourceKeys: sourceKeys,
      folderName: directory.rootName,
      entriesToDelete: expectedSnapshot.entries.length,
      categoriesToDelete: expectedSnapshot.categories.length,
      tagsToDelete: expectedSnapshot.tags.length,
      entriesToImport: incoming.entries.length,
      categoriesToImport: incoming.categories.length,
      tagsToImport: incoming.tags.length,
      diagnostics: diagnostics,
      ignoredNonMarkdownCount: directory.ignoredNonMarkdownCount,
    );
  }

  _ParseOutcome _parseFile(Uint8List bytes) {
    final String text;
    try {
      text = utf8.decode(_stripUtf8Bom(bytes), allowMalformed: false);
    } on FormatException {
      return const _ParseFailure(DirectoryImportSkipCode.invalidUtf8);
    }
    final split = _splitFrontmatter(text);
    final metadata = _parseFrontmatter(split.frontmatter);
    return _ParseSuccess(
      _ParsedMarkdown(
        title: metadata.title,
        tags: metadata.tags,
        body: split.body,
      ),
    );
  }
}

/// Normalizes one Markdown file without changing body bytes.
final class _ParsedMarkdown {
  const _ParsedMarkdown({
    required this.title,
    required this.tags,
    required this.body,
  });

  final String? title;
  final List<String> tags;
  final String body;
}

sealed class _ParseOutcome {
  const _ParseOutcome();
}

final class _ParseSuccess extends _ParseOutcome {
  const _ParseSuccess(this.markdown);

  final _ParsedMarkdown markdown;
}

final class _ParseFailure extends _ParseOutcome {
  const _ParseFailure(this.code);

  final DirectoryImportSkipCode code;
}

final class _CategoryDraft {
  const _CategoryDraft({
    required this.id,
    required this.name,
    required this.normalizedName,
    required this.sortOrder,
  });

  final String id;
  final String name;
  final String normalizedName;
  final int sortOrder;
}

final class _TagDraft {
  const _TagDraft({
    required this.id,
    required this.name,
    required this.normalizedName,
  });

  final String id;
  final String name;
  final String normalizedName;
}

Uint8List _stripUtf8Bom(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return Uint8List.sublistView(bytes, 3);
  }
  return bytes;
}

String? _normalizePosixPath(String value) {
  final replaced = value.replaceAll('\\', '/');
  final segments = replaced
      .split('/')
      .where((segment) => segment.isNotEmpty && segment != '.')
      .toList();
  if (segments.isEmpty || segments.any((segment) => segment == '..')) {
    return null;
  }
  return segments.join('/');
}

String _fileStem(String fileName) {
  if (fileName.length > 3 && fileName.toLowerCase().endsWith('.md')) {
    return fileName.substring(0, fileName.length - 3);
  }
  return fileName;
}

({String? frontmatter, String body}) _splitFrontmatter(String text) {
  final String firstLineBreak;
  if (text.startsWith('---\r\n')) {
    firstLineBreak = '\r\n';
  } else if (text.startsWith('---\n')) {
    firstLineBreak = '\n';
  } else {
    return (frontmatter: null, body: text);
  }
  final firstLineEnd = 3 + firstLineBreak.length;
  var cursor = firstLineEnd;
  while (cursor <= text.length) {
    final lineStart = cursor;
    final lineFeed = text.indexOf('\n', lineStart);
    final hasNewline = lineFeed != -1;
    final lineEnd = hasNewline ? lineFeed : text.length;
    var contentEnd = lineEnd;
    if (contentEnd > lineStart && text.codeUnitAt(contentEnd - 1) == 0x0D) {
      contentEnd--;
    }
    final line = text.substring(lineStart, contentEnd);
    if (line == '---') {
      final frontmatter = text.substring(firstLineEnd, lineStart);
      final body = hasNewline ? text.substring(lineFeed + 1) : '';
      return (frontmatter: frontmatter, body: body);
    }
    if (!hasNewline) {
      break;
    }
    cursor = lineFeed + 1;
  }
  return (frontmatter: null, body: text);
}

({String? title, List<String> tags}) _parseFrontmatter(String? frontmatter) {
  if (frontmatter == null || frontmatter.isEmpty) {
    return (title: null, tags: const []);
  }
  final lines = frontmatter
      .split('\n')
      .map(
        (line) =>
            line.endsWith('\r') ? line.substring(0, line.length - 1) : line,
      )
      .toList();
  String? title;
  final tags = <String>[];
  var index = 0;
  while (index < lines.length) {
    final line = lines[index];
    if (line.startsWith(' ') || line.startsWith('\t')) {
      index++;
      continue;
    }
    final trimmedLeft = line.trimLeft();
    if (trimmedLeft.isEmpty || trimmedLeft.startsWith('#')) {
      index++;
      continue;
    }
    final colon = trimmedLeft.indexOf(':');
    if (colon <= 0) {
      index++;
      continue;
    }
    final key = trimmedLeft.substring(0, colon).trim().toLowerCase();
    final valuePart = trimmedLeft.substring(colon + 1).trim();
    if (key == 'title') {
      final scalar = _unquoteScalar(valuePart);
      if (scalar.isNotEmpty) {
        title = scalar;
      }
      index++;
      continue;
    }
    if (key == 'tags') {
      if (valuePart.startsWith('[') && valuePart.endsWith(']')) {
        final inner = valuePart.substring(1, valuePart.length - 1);
        for (final part in _splitInlineYamlList(inner)) {
          final item = _unquoteScalar(part);
          if (item.isNotEmpty) {
            tags.add(item);
          }
        }
        index++;
        continue;
      }
      if (valuePart.isNotEmpty) {
        final item = _unquoteScalar(valuePart);
        if (item.isNotEmpty) {
          tags.add(item);
        }
        index++;
        continue;
      }
      index++;
      while (index < lines.length) {
        final listLine = lines[index].trimLeft();
        if (listLine.isEmpty) {
          index++;
          continue;
        }
        if (!listLine.startsWith('-')) {
          break;
        }
        if (listLine.length > 1 &&
            listLine.codeUnitAt(1) != 0x20 &&
            listLine.codeUnitAt(1) != 0x09) {
          break;
        }
        final item = _unquoteScalar(listLine.substring(1).trim());
        if (item.isNotEmpty) {
          tags.add(item);
        }
        index++;
      }
      continue;
    }
    index++;
  }
  return (title: title, tags: tags);
}

String _unquoteScalar(String raw) {
  var value = raw.trim();
  if (value.length >= 2) {
    final first = value[0];
    final last = value[value.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      value = value.substring(1, value.length - 1).trim();
    }
  }
  return value;
}

List<String> _splitInlineYamlList(String inner) {
  final parts = <String>[];
  final buffer = StringBuffer();
  String? quote;
  for (var i = 0; i < inner.length; i++) {
    final char = inner[i];
    if (quote != null) {
      if (char == quote) {
        quote = null;
      }
      buffer.write(char);
    } else if (char == '"' || char == "'") {
      quote = char;
      buffer.write(char);
    } else if (char == ',') {
      parts.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  parts.add(buffer.toString());
  return parts;
}

bool _listEquals<T>(List<T> first, List<T> second) {
  if (first.length != second.length) {
    return false;
  }
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) {
      return false;
    }
  }
  return true;
}

bool _bytesEqual(Uint8List first, Uint8List second) {
  if (identical(first, second)) {
    return true;
  }
  if (first.length != second.length) {
    return false;
  }
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) {
      return false;
    }
  }
  return true;
}
