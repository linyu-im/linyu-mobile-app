import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:linyu/core/models.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

String bytesText(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).ceil()} KB';
}

Future<String> mediaPath(String ext) async {
  final dir = await getTemporaryDirectory();
  return '${dir.path}/${const Uuid().v4()}.$ext';
}

Future<DriveFile?> pickFile({int remaining = 1 << 30}) async {
  final selection = await FilePicker.pickFiles();
  if (selection.isEmpty || selection.first.path == null) return null;
  final path = selection.first.path!;
  final name = selection.first.name;
  final src = File(path);
  final bytes = await src.length();
  if (bytes > remaining) throw const FileSystemException('空间不足');
  final ext = name.split('.').last.toLowerCase();
  final kind = switch (ext) {
    'jpg' || 'jpeg' || 'png' || 'webp' || 'gif' || 'heic' => 'img',
    'mp4' || 'mov' => 'video',
    'pdf' => 'pdf',
    'xls' || 'xlsx' => 'xlsx',
    'doc' || 'docx' => 'docx',
    _ => 'txt',
  };
  final file = src;
  return DriveFile(
    id: const Uuid().v4(),
    name: name,
    size: bytesText(bytes),
    exactBytes: bytes,
    kind: kind,
    image: kind == 'img' ? file.path : null,
    localPath: file.path,
  );
}
