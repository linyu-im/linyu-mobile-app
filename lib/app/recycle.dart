part of 'workspace.dart';

const _recyclePath = 'cloud-drive/v1/space-recycle/user';

/// The server assigns a fresh recycle ID each time the same file is deleted.
class RecycleItem {
  const RecycleItem(this.id, this.file, this.deletedAt, this.expiresAt);
  final String id;
  final DriveFile file;
  final DateTime? deletedAt;
  final DateTime? expiresAt;
}

enum RecycleAction { restore, delete, clear }

// Keep the bin out of the persistent workspace and out of the chat file picker.
final recycleProvider = FutureProvider.autoDispose<List<RecycleItem>>(
  (ref) => ref.watch(workspaceProvider.notifier).loadRecycle(),
  retry: (_, _) => null,
);

extension RecycleApi on WorkspaceController {
  Future<List<RecycleItem>> loadRecycle() async {
    final result = await api.post('$_recyclePath/list');
    // LocalTime is serialized by linyu-server as a wall clock in UTC+8.
    DateTime? parse(String value) => DateTime.tryParse('$value+08:00')?.toLocal();
    return [
      for (final row in rows(result))
        if (field(row, 'id').isNotEmpty)
          RecycleItem(
            field(row, 'id'),
            map.file(row, shared: true),
            parse(field(row, 'createdAt')),
            parse(field(row, 'expireAt')),
          ),
    ];
  }

  Future<bool> changeRecycle(RecycleAction action, List<String> ids) async {
    if (action == RecycleAction.clear && ids.isNotEmpty) return false;
    if (action != RecycleAction.clear && ids.isEmpty) return false;
    if (ids.any((id) => id.isEmpty)) return false;
    return run('driveWrite', () async {
      if (action == RecycleAction.clear) {
        await api.post('$_recyclePath/clear');
      } else {
        await api.post('$_recyclePath/${action.name}', {'spaceRecycleIds': ids});
      }
      if (!alive) return;
      await loadDrive();
    });
  }
}
