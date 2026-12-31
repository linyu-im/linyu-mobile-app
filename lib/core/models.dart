import 'package:freezed_annotation/freezed_annotation.dart';

part 'models.freezed.dart';
part 'models.g.dart';

typedef Json = Map<String, Object?>;

@freezed
abstract class DriveFile with _$DriveFile {
  const DriveFile._();
  const factory DriveFile({
    required String id,
    required String name,
    required String size,
    required String kind,
    // Original MIME type or extension from the sender, independent of the icon.
    String? fileType,
    String? image,
    String? folder,
    String? localPath,
    String? url,
    @Default(false) bool directory,
    @Default('root') String parent,
    int? exactBytes,
  }) = _DriveFile;
  factory DriveFile.fromJson(Json json) => _$DriveFileFromJson(json);
  int get bytes {
    final parts = size.split(' ');
    return exactBytes ??
        ((double.tryParse(parts.first) ?? 0) *
                (const {'KB': 1024, 'MB': 1048576, 'GB': 1073741824}[parts.last] ?? 1))
            .round();
  }
}

@freezed
abstract class Message with _$Message {
  const factory Message({
    required int id,
    required String text,
    @Default(false) bool mine,
    String? author,
    String? image,
    String? quote,
    String? quoteId,
    String? stickerUrl,
    String? messageType,
    String? remoteId,
    @Default(<String>[]) List<String> mentions,
    int? voice,
    String? transcript,
    String? voicePath,
    int? sticker,
    DriveFile? file,
    @Default(false) bool cloud,
    String? card,
    @Default(<DriveFile>[]) List<DriveFile> sharedFiles,
    @Default('') String sentAt,
    @Default('') String clock,
    @Default('今天') String day,
  }) = _Message;
  factory Message.fromJson(Json json) => _$MessageFromJson(json);
}

@freezed
abstract class Announcement with _$Announcement {
  const factory Announcement({
    required int id,
    required String author,
    required int created,
    required String text,
    @Default(false) bool pinned,
  }) = _Announcement;
  factory Announcement.fromJson(Json json) => _$AnnouncementFromJson(json);
}

@freezed
abstract class Peer with _$Peer {
  const Peer._();
  const factory Peer({
    required String id,
    required String name,
    @Default('') String accountKey,
    @Default('') String avatarUrl,
    @Default('') String chatId,
    @Default('') String session,
    @Default('') String cover,
    @Default(0) int memberCount,
    @Default('') String description,
    @Default(false) bool guest,
    @Default('') String time,
    @Default(0) int unread,
    @Default(false) bool pinned,
    @Default(false) bool muted,
    @Default(false) bool removed,
    @Default(false) bool hidden,
    @Default(false) bool mention,
    @Default('') String draft,
    @Default(0) int sort,
    @Default(<Message>[]) List<Message> messages,
    List<String>? members,
    @Default(<String, String>{}) Map<String, String> memberAliases,
    String? ownerId,
    @Default(<String>[]) List<String> adminIds,
    @Default(<Announcement>[]) List<Announcement> notices,
    @Default('') String remark,
    @Default('') String tag,
    @Default('nothing') String mood,
    @Default('') String signature,
    @Default('') String account,
    @Default('') String letter,
  }) = _Peer;
  factory Peer.fromJson(Json json) => _$PeerFromJson(json);
  bool get group => members != null;
  bool get admin => ownerId == 'me' || adminIds.contains('me');

  // Group owners can also remove admins. Nobody can remove themselves here.
  Set<String> get removableMemberIds {
    if (!admin) return const {};
    final excluded = {'me', ownerId, if (ownerId != 'me') ...adminIds};
    return {
      for (final key in members ?? <String>[])
        if (!excluded.contains(key)) key,
    };
  }

  String get label => remark.isEmpty ? name : remark;
  // Match the desktop name resolver without overwriting the user's contact card.
  String memberLabel(Peer member) {
    final alias = memberAliases[member.id]?.trim();
    if (alias != null && alias.isNotEmpty) return alias;
    final remark = member.remark.trim();
    return remark.isNotEmpty ? remark : member.name;
  }

  String get handle => account.isEmpty ? id : account;
}

@freezed
abstract class Reply with _$Reply {
  const factory Reply({
    required String who,
    required String text,
    String? replyTo,
    @Default('') String id,
    @Default('刚刚') String time,
  }) = _Reply;
  factory Reply.fromJson(Json json) => _$ReplyFromJson(json);
}

@freezed
abstract class Moment with _$Moment {
  const Moment._();
  static const maxPhotos = 9;

  // Older saved timelines only have a single cover image.
  List<String> get photos => images.isNotEmpty ? images : [?image];

  const factory Moment({
    required int id,
    required String who,
    required String text,
    @Default(<String>[]) List<String> images,
    String? image,
    @Default(0) int count,
    @Default(false) bool liked,
    @Default(<String>[]) List<String> likerIds,
    @Default('刚刚') String time,
    @Default(<Reply>[]) List<Reply> comments,
    @Default('公开') String audience,
    @Default(<String>[]) List<String> audienceIds,
  }) = _Moment;
  factory Moment.fromJson(Json json) => _$MomentFromJson(json);
}

enum AlertPreview { full, sender, hidden }

@freezed
abstract class Workspace with _$Workspace {
  const Workspace._();
  const factory Workspace({
    required List<Peer> threads,
    required List<Moment> posts,
    required List<DriveFile> files,
    required List<String> stickers,
    required Map<String, String> moods,
    required List<String> privacy,
    required Peer me,
    @Default(0) int quota,
    @Default(0) int bytesUsed,
    @Default(<Json>[]) List<Json> applications,
    @Default(<Json>[]) List<Json> events,
    @Default(<Json>[]) List<Json> enterprises,
    @Default(<String, String>{}) Map<String, String> moodIcons,
    @Default(<String, String>{}) Map<String, String> moodNames,
    @Default(<int>[]) List<int> feedIds,
    @Default(<String, List<int>>{}) Map<String, List<int>> timelines,
    @Default(<int>[]) List<int> favorites,
    @Default(<String>[]) List<String> recent,
    @Default(false) bool noticesRead,
    @Default(false) bool dark,
    @Default(true) bool alerts,
    bool? callAlerts,
    @Default(AlertPreview.sender) AlertPreview alertPreview,
    @Default(true) bool inAppBanner,
    @Default(true) bool messageSound,
    @Default(true) bool callSound,
    @Default(true) bool callVibration,
    @Default(<String>[]) List<String> folders,
  }) = _Workspace;
  factory Workspace.fromJson(Json json) => _$WorkspaceFromJson(json);
  // Migrate the original combined toggle until the first independent edit.
  bool get notifyCalls => callAlerts ?? alerts;
  bool get anyAlerts => alerts || notifyCalls;
  Peer peer(String id) => id == 'me'
      ? me
      : threads.firstWhere(
          (p) => p.id == id,
          orElse: () => Peer(id: id, name: '群成员', removed: true),
        );
  List<Peer> get active => threads.where((p) => !p.removed && !p.guest).toList();
  List<Peer> get friends =>
      active.where((p) => !p.group).toList()..sort((a, b) => a.letter.compareTo(b.letter));
  List<Peer> get inbox =>
      threads.where((p) => !p.hidden && !p.removed).toList()
        ..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.sort.compareTo(a.sort));
  int get unread => inbox.fold(0, (sum, p) => sum + (p.muted ? 0 : p.unread));
  int get used => bytesUsed;
  int get waiting => applications
      .where((r) => r['type'] == 'friend' && r['peerId'] == me.accountKey && r['status'] == 'wait')
      .length;
  bool get groupBadge =>
      !noticesRead &&
      (events.isNotEmpty ||
          applications.any(
            (item) =>
                item['type'] == 'group' &&
                item['userId'] != me.accountKey &&
                item['status'] == 'wait',
          ));
  bool get contactBadge => waiting > 0 || groupBadge;
}
