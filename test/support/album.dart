import 'dart:io';
import 'dart:typed_data';

import 'package:linyu/platform/album.dart';
import 'package:photo_manager/photo_manager.dart';

class TestAlbum extends AlbumSource {
  TestAlbum({this.permission = PermissionState.authorized, this.count = 12});
  PermissionState permission;
  int count;
  final exported = <String>[];
  final requests = <int>[];
  final unavailable = <String>{};
  @override
  Future<void> manage(RequestType type) async {}
  @override
  Future<bool> available(AssetEntity asset) async => !unavailable.contains(asset.id);
  final bytes = File('assets/sticker/0.png').readAsBytesSync();
  @override
  Future<PermissionState> access(RequestType type, {required bool request}) async => permission;
  @override
  Future<List<AssetPathEntity>> albums(RequestType type) async => [
    AssetPathEntity(id: 'all', name: 'All', isAll: true, type: type),
    AssetPathEntity(id: 'camera', name: '相机', type: type),
  ];
  @override
  Future<List<AssetEntity>> page(AssetPathEntity album, int index, int size) async {
    requests.add(index);
    return [
      for (var i = index * size; i < count && i < (index + 1) * size; i++)
        AssetEntity(
          id: '$i',
          typeInt: album.type == RequestType.common && i == 3 ? 2 : 1,
          width: 100,
          height: 100,
          title: 'image-$i.png',
          duration: 65,
        ),
    ];
  }

  @override
  Future<Uint8List?> thumb(AssetEntity asset, int size) async => bytes;
  @override
  Future<PickedMedia> export(AssetEntity asset, bool original) async {
    exported.add('${asset.id}/$original');
    return PickedMedia('assets/sticker/${asset.id}.png');
  }
}
