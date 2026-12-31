import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/storage.dart';
import 'package:path_provider/path_provider.dart';

final storageReaderProvider = Provider((ref) {
  final api = ref.watch(sessionProvider);
  return StorageReader(api.store, api.origin, api.userId);
});

class DiskUsage {
  const DiskUsage({
    required this.total,
    required this.free,
    required this.resources,
    required this.data,
  });
  final int total, free, resources, data;
  int get used => resources + data;
  static Future<DiskUsage?> read() async {
    try {
      const channel = MethodChannel('chat.linyu.mobile/storage');
      final values = await channel.invokeMapMethod<String, int>('usage');
      if (values == null) return null;
      return DiskUsage(
        total: values['total'] ?? 0,
        free: values['free'] ?? 0,
        resources: values['resources'] ?? 0,
        data: values['data'] ?? 0,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

typedef TempCopy = ({File file, DateTime modified, int size});
typedef OtherHistory = ({String key, String syncKey, int bytes});

class UsageReport {
  const UsageReport(this.disk, this.files, this.histories, this.others);
  final DiskUsage? disk;
  final List<TempCopy> files;
  final Map<String, int> histories;
  final List<OtherHistory> others;
  int get cache => files.fold(0, (sum, e) => sum + e.size);
  int get chat => histories.values.fold(0, (sum, e) => sum + e);
  int get other => others.fold(0, (sum, e) => sum + e.bytes);
  int get accounted => cache + chat + other;
}

class StorageReader {
  StorageReader(this.store, this.origin, this.userId);
  final LocalStore store;
  final String origin, userId;

  // Only mediaPath() exports, never arbitrary picker files, external originals
  // or directories used by the OS. Exclude active exports and pending media.
  static final _export = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(jpg|m4a)$',
  );
  Future<Directory> temporaryDirectory() => getTemporaryDirectory();
  Future<DiskUsage?> diskUsage() => DiskUsage.read();

  Future<Set<String>> _references() async {
    final references = <String>{};
    final rows = await store
        .customSelect(
          "SELECT body FROM snapshots WHERE (scope LIKE '[\"mobile-v2\",%' OR scope LIKE '%,\"outbox\"]') AND (instr(body, '.jpg') > 0 OR instr(body, '.m4a') > 0)",
        )
        .get();
    final name = RegExp(r'[0-9a-f-]{36}\.(?:jpg|m4a)');
    for (final row in rows) {
      references.addAll(name.allMatches(row.read<String>('body')).map((v) => v[0]!));
    }
    return references;
  }

  Future<List<TempCopy>> _files() async {
    final root = await temporaryDirectory();
    final cutoff = DateTime.now().subtract(const Duration(days: 1));
    final files = <TempCopy>[];
    await for (final file in root.list(followLinks: false)) {
      if (file is! File || !_export.hasMatch(file.uri.pathSegments.last)) continue;
      final info = await file.stat();
      if (info.type == FileSystemEntityType.file && info.modified.isBefore(cutoff)) {
        files.add((file: file, modified: info.modified, size: info.size));
      }
    }
    if (files.isEmpty) return files;
    final protected = await _references();
    return files..removeWhere((e) => protected.contains(e.file.uri.pathSegments.last));
  }

  Future<UsageReport> measure() async {
    final disk = diskUsage();
    final files = await _files();
    // Count bytes in SQLite on the database worker, without decoding chat
    // payloads on the UI isolate. Only the three-part history key holds a list.
    final rows = await store
        .customSelect(
          "SELECT scope, length(CAST(body AS BLOB)) AS bytes FROM snapshots WHERE substr(body,1,1) = '[' AND body <> '[]'",
        )
        .get();
    final histories = <String, int>{};
    final others = <OtherHistory>[];
    for (final row in rows) {
      final key = row.read<String>('scope');
      final Object? parts;
      try {
        parts = jsonDecode(key);
      } on FormatException {
        continue;
      }
      if (parts is! List<Object?> ||
          parts.length != 3 ||
          parts.any((v) => v is! String || v.isEmpty)) {
        continue;
      }
      final server = parts[0]! as String;
      final id = parts[1]! as String;
      final session = parts[2]! as String;
      if (!(server.startsWith('https://') || server.startsWith('http://')) ||
          session.startsWith('hidden:')) {
        continue;
      }
      final bytes = row.read<int>('bytes');
      if (server == origin && id == userId) {
        histories[session] = bytes;
      } else {
        others.add((key: key, syncKey: jsonEncode([...parts, 'synced']), bytes: bytes));
      }
    }
    return UsageReport(await disk, files, histories, others);
  }

  Future<int> clearCache(UsageReport report) async {
    // Re-check the allowlist, references and identity after the dialog.
    final eligible = {for (final e in await _files()) e.file.path: e};
    var removed = 0;
    for (final entry in report.files) {
      final file = entry.file;
      final check = eligible[file.path];
      if (check == null || check.modified != entry.modified || check.size != entry.size) continue;
      try {
        if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file) {
          continue;
        }
        await file.delete();
        removed += entry.size;
      } on FileSystemException {
        // Another process or the OS may have reclaimed this file.
      }
    }
    return removed;
  }

  // For inactive logins only remove re-fetchable history and its sync cursor.
  // Keep account data, drafts, unsent payloads and local deletion boundaries.
  Future<void> clearOtherCaches(UsageReport report) => store.transaction(() async {
    for (final item in report.others) {
      final parts = jsonDecode(item.key) as List<Object?>;
      if (parts.length != 3 ||
          (parts[0] == origin && parts[1] == userId) ||
          (parts[2]! as String).startsWith('hidden:')) {
        continue;
      }
      await store.customUpdate(
        'DELETE FROM snapshots WHERE scope IN (?,?)',
        variables: [Variable(item.key), Variable(item.syncKey)],
      );
    }
  });
}
