import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

part 'storage.g.dart';

class Snapshots extends Table {
  TextColumn get scope => text()();
  TextColumn get body => text()();

  @override
  Set<Column<Object>> get primaryKey => {scope};
}

@DriftDatabase(tables: [Snapshots])
class LocalStore extends _$LocalStore {
  LocalStore(super.e);
  static Future<LocalStore> open() async {
    final dir = await getApplicationSupportDirectory();
    return LocalStore(NativeDatabase.createInBackground(File('${dir.path}/linyu.sqlite')));
  }

  @override
  int get schemaVersion => 1;
  Future<String?> read(String scope) async {
    final row = await customSelect(
      'SELECT body FROM snapshots WHERE scope=?',
      variables: [Variable(scope)],
    ).getSingleOrNull();
    return row?.read<String>('body');
  }

  Future<void> write(String scope, String body) =>
      customStatement('INSERT OR REPLACE INTO snapshots (scope,body) VALUES (?,?)', [scope, body]);
}
