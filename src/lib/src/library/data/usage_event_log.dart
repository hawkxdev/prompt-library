/// Usage event JSONL sink.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/library_usage.dart';

/// Append-only boundary for usage events.
abstract interface class UsageEventLog {
  /// Appends one event; failures are isolated from callers.
  Future<void> append(LibraryUsageEvent event);
}

/// No-op log used when no file path is configured.
final class NoopUsageEventLog implements UsageEventLog {
  /// Creates no-op log.
  const NoopUsageEventLog();

  @override
  Future<void> append(LibraryUsageEvent event) async {}
}

/// Best-effort append-only JSONL file log.
///
/// The file is never read or parsed here, so a missing or corrupt file cannot
/// break startup or copying. Every write failure is swallowed.
final class UsageEventJsonlLog implements UsageEventLog {
  /// Creates JSONL log at [path] or at the application-support file.
  UsageEventJsonlLog({String? path, Future<String> Function()? resolvePath})
    : _resolvePath = resolvePath ?? _defaultPath {
    _path = path;
  }

  /// Default file name inside application-support storage.
  static const String fileName = 'usage_events.jsonl';

  String? _path;
  final Future<String> Function() _resolvePath;
  Future<void> _tail = Future<void>.value();

  static Future<String> _defaultPath() async {
    final directory = await getApplicationSupportDirectory();
    return p.join(directory.path, fileName);
  }

  @override
  Future<void> append(LibraryUsageEvent event) {
    final line = '${formatUsageEventJsonLine(event)}\n';
    final operation = _tail.then((_) => _write(line));
    _tail = operation;
    return operation;
  }

  Future<void> _write(String line) async {
    try {
      final path = _path ??= await _resolvePath();
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsString(line, mode: FileMode.append, flush: true);
    } on Object {
      // Clipboard success and SQLite metadata remain authoritative.
    }
  }
}
