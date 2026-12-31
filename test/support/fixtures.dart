import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/im/session.dart';

class MemoryStore extends Fake implements LocalStore {
  final data = <String, String>{};
  @override
  Future<String?> read(String scope) async => data[scope];
  @override
  Future<void> write(String scope, String body) async {
    data[scope] = body;
  }
}

/// Deterministic HTTP response fixtures for layout tests. No production data or network.
class LayoutSession extends LiveSession {
  LayoutSession() : super('https://test.invalid', MemoryStore(), platform: 'android') {
    userId = 'self';
  }
  static const friend = {
    'id': '1',
    'peerId': 'he',
    'peerName': '夏禾',
    'sessionId': 'user1',
    'sceneType': 'user',
  };
  static const group = {
    'id': '2',
    'peerId': 'design',
    'peerName': '林语设计小组',
    'groupName': '林语设计小组',
    'sessionId': 'group1',
    'sceneType': 'group',
  };
  final historyByRoom = <String, List<Json>>{};
  @override
  Future<List<Json>> cached(String session) async => historyByRoom[session] ?? [];
  @override
  Future<PendingText?> pending(String session) async => null;
  @override
  Future<List<Json>> history(Json chat, {int page = 1}) => cached(field(chat, 'sessionId'));
  @override
  Future<void> sendPayload(
    String session,
    String text,
    Json payload, {
    required String clientId,
    bool keepDraft = false,
  }) async {
    (historyByRoom[session] ??= []).add({
      ...payload,
      'fromId': userId,
      'id': '100',
      'sessionId': session,
    });
  }

  @override
  Future<Object?> post(String path, [Object? body]) async {
    return switch (path.replaceFirst('basic/v1/', '')) {
      'user/current/info' => {'id': userId, 'username': '林一', 'account': 'linyi'},
      'user/info' => {'id': 'he', 'username': '夏禾', 'account': 'xiahe'},
      'contacts/friend/list' => [friend],
      'contacts/group/list' => [group],
      'chat/list' => [friend, group],
      'group/info' => {
        'info': {'id': 'design', 'ownerUserId': userId, 'name': '林语设计小组'},
      },
      'group/member/list' => [
        {'userId': userId},
        {'userId': 'he'},
      ],
      'group/notice/list' => [
        {'id': '114', 'publisherUserId': userId, 'content': '周五下午开会'},
      ],
      'moment/page' => {
        'records': [
          {
            'moment': {'id': '16', 'userId': 'self', 'textContent': '把闹钟调早一小时，刚好赶上这片海。'},
          },
        ],
      },
      'cloud-drive/v1/space/user/info' => {'quotaBytes': 1073741824, 'usedBytes': 512},
      'cloud-drive/v1/space/user/file/list/all' => [
        {'id': '11', 'fileName': '活动预算.xlsx', 'fileSize': 512},
      ],
      _ => <Json>[],
    };
  }
}
