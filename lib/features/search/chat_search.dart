import 'package:linyu/core/models.dart';
import 'package:linyu/features/chats/message_summary.dart';

enum SearchKind {
  all('全部'),
  image('图片'),
  file('文件'),
  voice('语音');

  const SearchKind(this.label);
  final String label;
}

typedef SearchFilter = ({String text, SearchKind kind});
typedef HistoryQuery = ({SearchFilter filter, HistoryDates? dates});

/// The gateway serializes China local dates. Match the stored calendar day,
/// never the abbreviated, locale-dependent time shown in the inbox.
class HistoryDates {
  HistoryDates(this.start, this.end)
    : assert(!end.isBefore(start)),
      first = key(start),
      last = key(end);

  final DateTime start;
  final DateTime end;
  final String first;
  final String last;
  bool get single => first == last;
  static String key(DateTime day) => day.toIso8601String().substring(0, 10);
  static DateTime get today {
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    return DateTime(now.year, now.month, now.day);
  }

  bool includes(String day) =>
      day.length == 10 && day.compareTo(first) >= 0 && day.compareTo(last) <= 0;

  String get label {
    String md(DateTime day) => '${day.month}月${day.day}日';
    final from = '${start.year}年${md(start)}';
    if (single) return from;
    final year = start.year == end.year ? '' : '${end.year}年';
    return '$from – $year${md(end)}';
  }
}

typedef MessageHit = ({Message message, String preview});
typedef ConversationHit = ({Peer peer, MessageHit latest, int count});

class SearchResults {
  final contacts = <Peer>[];
  final groups = <Peer>[];
  final conversations = <ConversationHit>[];
  final messages = <MessageHit>[];
  bool hasNext = false;

  bool get empty => contacts.isEmpty && groups.isEmpty && conversations.isEmpty && messages.isEmpty;
}

String? _match(Message m, String term, SearchKind kind) {
  final allowed = switch (kind) {
    SearchKind.file => m.file != null || m.sharedFiles.isNotEmpty,
    SearchKind.image => m.image != null,
    SearchKind.voice => m.voice != null,
    SearchKind.all => true,
  };
  if (!allowed) return null;
  final summary = m.image != null && m.text.trim().isNotEmpty ? m.text : messageSummary(m);
  if (term.isEmpty || summary.toLowerCase().contains(term)) return summary;
  if (summary != m.text && m.text.toLowerCase().contains(term)) return m.text;
  if (m.transcript?.toLowerCase().contains(term) ?? false) return m.transcript;
  if (m.file?.name.toLowerCase().contains(term) ?? false) return '[文件] ${m.file!.name}';
  for (final file in m.sharedFiles) {
    if (file.name.toLowerCase().contains(term)) return '[云盘分享] ${file.name}';
  }
  return null;
}

/// Search the account's already filtered local history. Keep only a count and
/// the latest match per room in overview, and a bounded page inside a room.
/// Yield between batches so a newer query or a popped page can cancel work.
Future<SearchResults?> searchChats(
  Iterable<Peer> peers,
  SearchFilter filter, {
  HistoryDates? dates,
  required String? room,
  required bool history,
  required int limit,
  required bool Function() cancelled,
}) async {
  final result = SearchResults();
  final term = filter.text.trim().toLowerCase();
  final overview = room == null;
  if (overview && dates == null && term.isEmpty && filter.kind == SearchKind.all) return result;
  var work = 0;
  for (final p in peers) {
    if (++work % 512 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (cancelled()) return null;
    }
    if (p.removed || (p.hidden && p.guest) || (!overview && p.id != room)) continue;
    if (overview &&
        dates == null &&
        !history &&
        filter.kind == SearchKind.all &&
        [p.label, p.name, p.handle].any((s) => s.toLowerCase().contains(term))) {
      (p.group ? result.groups : result.contacts).add(p);
    }
    MessageHit? latest;
    var count = 0;
    for (final m in p.messages.reversed) {
      if (++work % 512 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) return null;
      }
      if (dates != null && !dates.includes(m.day)) continue;
      final preview = _match(m, term, filter.kind);
      if (preview == null) continue;
      if (overview) {
        latest ??= (message: m, preview: preview);
        count++;
      } else {
        if (result.messages.length == limit) {
          result.hasNext = true;
          return result;
        }
        result.messages.add((message: m, preview: preview));
      }
    }
    if (latest != null) result.conversations.add((peer: p, latest: latest, count: count));
  }
  result.conversations.sort((a, b) => b.latest.message.id.compareTo(a.latest.message.id));
  return result;
}
