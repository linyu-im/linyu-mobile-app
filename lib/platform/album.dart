import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/platform/picker.dart';
import 'package:photo_manager/photo_manager.dart';

final albumProvider = Provider((_) => const AlbumSource());

class PickedMedia {
  const PickedMedia(this.path, {this.poster, this.size = 0});
  final int size;
  final String path;
  final String? poster;
  bool get video => poster != null;
  Message asMessage() {
    if (!video) return Message(id: 0, text: '[图片]', image: path);
    final file = File(path);
    return Message(
      id: 0,
      text: '[视频]',
      messageType: 'video',
      file: DriveFile(
        id: '',
        name: file.uri.pathSegments.last,
        kind: 'video',
        localPath: path,
        image: poster,
        exactBytes: size,
        size: bytesText(size),
      ),
    );
  }
}

/// Only request video access for chat. No location permission is needed.
class AlbumSource {
  const AlbumSource();

  Future<void> manage(RequestType type) => PhotoManager.presentLimited(type: type);
  Future<bool> available(AssetEntity asset) => asset.exists;

  Future<PermissionState> access(RequestType type, {required bool request}) {
    final options = PermissionRequestOption(
      androidPermission: AndroidPermission(type: type, mediaLocation: false),
    );
    return request
        ? PhotoManager.requestPermissionExtend(requestOption: options)
        : PhotoManager.getPermissionState(requestOption: options);
  }

  Future<List<AssetPathEntity>> albums(RequestType type) => PhotoManager.getAssetPathList(
    type: type,
    filterOption: FilterOptionGroup(
      imageOption: const FilterOption(needTitle: true),
      videoOption: const FilterOption(needTitle: true),
    ),
  );

  Future<List<AssetEntity>> page(AssetPathEntity album, int index, int size) =>
      album.getAssetListPaged(page: index, size: size);

  Future<Uint8List?> thumb(AssetEntity asset, int size) {
    if (size <= 280) return asset.thumbnailDataWithSize(ThumbnailSize.square(size), quality: 86);
    final ratio = min(1.0, size / max(1, max(asset.width, asset.height)));
    return asset.thumbnailDataWithSize(
      ThumbnailSize(
        max(1, (asset.orientatedWidth * ratio).round()),
        max(1, (asset.orientatedHeight * ratio).round()),
      ),
      quality: size > 1920 ? 93 : 86,
    );
  }

  Future<PickedMedia> export(AssetEntity asset, bool original) async {
    if (asset.type == AssetType.video) {
      final file = await asset.file;
      final bytes = await thumb(asset, 640);
      if (file == null || bytes == null) throw const FileSystemException('视频暂不可用');
      final poster = await File(await mediaPath('jpg')).writeAsBytes(bytes);
      return PickedMedia(file.path, poster: poster.path, size: await file.length());
    }
    final title = (asset.title ?? '').toLowerCase();
    // Keep transparency and animation. Use the native image pipeline for
    // downsampling instead of loading full-resolution RGBA into Dart.
    if (!original &&
        !title.endsWith('.gif') &&
        !title.endsWith('.png') &&
        asset.width > 0 &&
        asset.height > 0) {
      final bytes = await thumb(asset, 1920);
      if (bytes != null && bytes.isNotEmpty) {
        final file = await File(await mediaPath('jpg')).writeAsBytes(bytes);
        return PickedMedia(file.path);
      }
    }
    final file = await asset.originFile;
    if (file == null || !await file.exists()) throw const FileSystemException('图片暂不可用');
    return PickedMedia(file.path);
  }
}
