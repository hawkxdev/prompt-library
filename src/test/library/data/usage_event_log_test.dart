/// Usage event JSONL log tests.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:prompt_library/src/library/data/usage_event_log.dart';
import 'package:prompt_library/src/library/models/library_usage.dart';

void main() {
  late Directory tempDirectory;

  setUp(() {
    tempDirectory = Directory.systemTemp.createTempSync('usage-log-test-');
  });

  tearDown(() {
    if (tempDirectory.existsSync()) {
      tempDirectory.deleteSync(recursive: true);
    }
  });

  LibraryUsageEvent event({
    String entryId = 'entry-1',
    LibraryCopySurface surface = LibraryCopySurface.desktop,
  }) {
    return LibraryUsageEvent(
      timestamp: DateTime.utc(2026, 9, 1, 10, 11, 12),
      usageKey: 'entry:coding|review',
      entryId: entryId,
      title: 'Review Checklist',
      categoryName: 'Coding',
      surface: surface,
    );
  }

  test('appends compact JSON lines and creates parent directories', () async {
    final path = p.join(tempDirectory.path, 'nested', 'usage_events.jsonl');
    final log = UsageEventJsonlLog(path: path);

    await log.append(event());
    await log.append(
      event(entryId: 'entry-2', surface: LibraryCopySurface.mobile),
    );

    final content = File(path).readAsStringSync();
    final lines = content.split('\n');
    expect(lines.last, isEmpty);
    expect(lines, hasLength(3));
    expect(lines[0], formatUsageEventJsonLine(event()));
    expect(
      lines[1],
      formatUsageEventJsonLine(
        event(entryId: 'entry-2', surface: LibraryCopySurface.mobile),
      ),
    );
  });

  test('appends to corrupt existing content without reading it', () async {
    final path = p.join(tempDirectory.path, 'usage_events.jsonl');
    File(path).writeAsStringSync('not json at all\n');
    final log = UsageEventJsonlLog(path: path);

    await log.append(event());

    final lines = File(path).readAsStringSync().split('\n');
    expect(lines, hasLength(3));
    expect(lines[0], 'not json at all');
    expect(lines[1], formatUsageEventJsonLine(event()));
    expect(lines[2], isEmpty);
  });

  test('isolates write failures without throwing', () async {
    final directoryPath = p.join(tempDirectory.path, 'blocked');
    Directory(directoryPath).createSync();
    final log = UsageEventJsonlLog(path: directoryPath);

    await expectLater(log.append(event()), completes);

    final failingResolve = UsageEventJsonlLog(
      resolvePath: () async => throw const FileSystemException('unavailable'),
    );
    await expectLater(failingResolve.append(event()), completes);
  });

  test('no-op log accepts events', () async {
    const log = NoopUsageEventLog();
    await expectLater(log.append(event()), completes);
  });
}
