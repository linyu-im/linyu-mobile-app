import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show FormData;
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/im/media.dart';

import 'support/fixtures.dart';

const _desktopBytes = 5 * 1024 * 1024;

class _UploadSession extends LayoutSession {
  _UploadSession(this.chunks, {this.chunkSize = _desktopBytes});
  final Map<int, List<int>> chunks;
  final int? chunkSize;
  final sent = <int>[];
  late Json merge;

  @override
  Future<Object?> post(String path, [Object? body]) async {
    if (path.endsWith('/check')) {
      return {
        'uploaded': false,
        'uploadedChunks': chunks.keys.map((id) => '$id').toList(),
        if (chunkSize != null) 'chunkSize': chunkSize,
      };
    }
    if (path.endsWith('/merge')) {
      merge = body! as Json;
      return 'test.bin';
    }
    final form = body! as FormData;
    final i = int.parse(Map.fromEntries(form.fields)['chunkIndex']!);
    sent.add(i);
    final bytes = BytesBuilder(copy: false);
    await form.files.single.value.finalize().forEach(bytes.add);
    chunks[i] = bytes.takeBytes();
    return null;
  }
}

void main() {
  late File file;
  final source = Uint8List(_desktopBytes + 17)..last = 127;
  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('drive-upload-');
    addTearDown(() => temp.delete(recursive: true));
    file = await File('${temp.path}/test.bin').writeAsBytes(source);
  });
  for (final size in [_desktopBytes, null]) {
    test(size == null ? '无分片长度信息时重新上传旧端的 4 MiB 断点' : '续传桌面端分片不重复首片，内容逐字节一致', () async {
      final first = size ?? 4 * 1024 * 1024;
      final api = _UploadSession({0: Uint8List.sublistView(source, 0, first)}, chunkSize: size);
      addTearDown(api.close);
      await MediaApi(api).uploadFile(file, 'test.bin', folder: 'root');
      final digest = await sha256.bind(Stream.fromIterable(api.chunks.values)).first;
      expect(digest, sha256.convert(source));
      expect(api.sent, size == null ? [0, 1] : [1]);
      expect(api.merge['chunkSize'], _desktopBytes);
      expect(api.chunks[1], hasLength(17));
    });
  }
  test('聊天文件与网盘使用相同的分片边界', () async {
    final api = _UploadSession({});
    addTearDown(api.close);
    await MediaApi(api).uploadFile(file, 'test.bin');
    expect(api.chunks[0], hasLength(_desktopBytes));
    expect(api.chunks[1], hasLength(17));
  });
}
