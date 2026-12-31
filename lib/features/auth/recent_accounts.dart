import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-local handles only. Signing out removes the separate session credential.
class RecentAccounts {
  const RecentAccounts(this._vault);

  final FlutterSecureStorage _vault;
  static const _limit = 10;

  // Callers pass the canonical origin from originOf, never the raw address field.
  String _key(String origin) => 'linyu.mobile.recent.v1.${base64Url.encode(utf8.encode(origin))}';

  Future<List<String>> read(String origin) async {
    final raw = await _vault.read(key: _key(origin));
    if (raw == null) return const [];
    try {
      final items = jsonDecode(raw);
      if (items is! List<Object?>) return const [];
      return items
          .whereType<String>()
          .map((a) => a.trim())
          .where((a) => a.isNotEmpty)
          .toSet()
          .take(_limit)
          .toList();
    } on FormatException {
      return const [];
    }
  }

  Future<void> remember(String origin, String account) async {
    final name = account.trim();
    if (name.isEmpty) return;
    final accounts = await read(origin);
    if (accounts.firstOrNull == name) return;
    final updated = {name, ...accounts}.take(_limit).toList();
    await _vault.write(key: _key(origin), value: jsonEncode(updated));
  }

  Future<void> forget(String origin, String account) async {
    final remaining = (await read(origin)).where((a) => a != account).toList();
    if (remaining.isEmpty) {
      await _vault.delete(key: _key(origin));
    } else {
      await _vault.write(key: _key(origin), value: jsonEncode(remaining));
    }
  }
}
