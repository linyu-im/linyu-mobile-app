import 'package:linyu/core/models.dart';

/// Never copy a private remark or a group alias into the wire format.
Message contactCard(Peer peer) => Message(id: 0, text: '[名片] ${peer.name}', card: peer.id);

/// An existing card carries the sender's original snapshot, including cards
/// for people not present in the local address book.
String publicCardName(Message message, Peer peer) {
  if (message.id != 0 && message.text.startsWith('[名片]')) {
    final name = message.text.substring('[名片]'.length).trim();
    if (name.isNotEmpty) return name;
  }
  if (!peer.removed && peer.name.trim().isNotEmpty) return peer.name.trim();
  return '林语用户';
}
