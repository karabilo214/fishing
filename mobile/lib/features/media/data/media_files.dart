import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

class MediaFiles {
  new({Future<Directory> Function()? root}) : _root = root ?? _defaultRoot;
  final Future<Directory> Function() _root;
  static Future<Directory> _defaultRoot() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/private-media',
  );
  Future<Directory> assetDirectory(String id) async {
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw const FormatException('Invalid private media identifier.');
    }
    return Directory('${(await _root()).path}/$id')
      ..createSync(recursive: true);
  }

  Future<File> resolve(String relative) async {
    if (relative.startsWith('/') ||
        relative.split('/').any((part) => part == '..' || part.isEmpty)) {
      throw const FormatException('Invalid private media path.');
    }
    return File('${(await _root()).path}/$relative');
  }

  Future<String> copyOriginal(String id, XFile source) async {
    final directory = await assetDirectory(id);
    final staging = File('${(await assetDirectory(id)).path}/original.partial');
    final sink = staging.openWrite();
    try {
      await sink.addStream(source.openRead());
      await sink.flush();
    } finally {
      await sink.close();
    }
    await staging.rename('${directory.path}/original.source');
    return '$id/original.source';
  }

  Future<MediaFileManifest> commitOutput(
    String id,
    String mode,
    String role,
    ProcessedMediaFile output, {
    bool downloaded = false,
  }) async {
    final directory = await assetDirectory(id);
    final canonicalDirectory = await directory.resolveSymbolicLinks();
    final file = File(await File(output.path).resolveSymbolicLinks());
    if (!file.path.startsWith('$canonicalDirectory${Platform.pathSeparator}')) {
      throw const FormatException('Invalid processing result.');
    }
    final bytes = await file.length();
    if (bytes <= 0 ||
        output.width <= 0 ||
        output.height <= 0 ||
        output.width > 4096 ||
        output.height > 4096 ||
        output.width * output.height >
            (output.mime == 'image/webp' ? 4194304 : 16000000) ||
        bytes >
            (role == 'thumbnail'
                ? 512 * 1024
                : (downloaded ? 100 : 8) * 1024 * 1024) ||
        role == 'thumbnail' && (output.width > 320 || output.height > 320)) {
      throw const FormatException('Invalid processing result.');
    }
    if (output.mime != 'image/jpeg' && output.mime != 'image/webp') {
      throw const FormatException('Invalid processing result.');
    }
    await verifyCleanImage(file, output.mime);
    final hash = (await sha256.bind(file.openRead()).first).toString();
    final extension = output.mime == 'image/jpeg' ? 'jpg' : 'webp';
    final relative = '$id/$mode-$role-$hash.$extension';
    final finalFile = await resolve(relative);
    if (finalFile.existsSync()) {
      await file.delete();
    } else {
      await file.rename(finalFile.path);
    }
    return MediaFileManifest(
      path: relative,
      mime: output.mime,
      width: output.width,
      height: output.height,
      bytes: bytes,
      sha256: hash,
      targetMet: output.targetMet,
    );
  }

  Future<void> deleteAsset(String id) async {
    final root = await _root();
    final directory = Directory('${root.path}/$id');
    if (directory.existsSync()) await directory.delete(recursive: true);
  }

  Future<void> deleteOriginal(String? path) async {
    if (path == null) return;
    final file = await resolve(path);
    if (file.existsSync()) await file.delete();
  }
}

/// Inspect container metadata before an output may enter an upload manifest.
Future<void> verifyCleanImage(File file, String mime) async {
  final data = await file.readAsBytes();
  void reject() =>
      throw const FormatException('Private image metadata is not clean.');
  if (mime == 'image/jpeg') {
    if (data.length < 4 || data[0] != 255 || data[1] != 216) reject();
    var offset = 2;
    while (offset < data.length) {
      if (data[offset++] != 255) reject();
      while (offset < data.length && data[offset] == 255) {
        offset++;
      }
      if (offset >= data.length) reject();
      final marker = data[offset++];
      if (marker == 218 || marker == 217) return;
      if (marker >= 224 && marker <= 239 && marker != 224 && marker != 238 ||
          marker == 254) {
        reject();
      }
      if (offset + 2 > data.length) reject();
      final length = data[offset] * 256 + data[offset + 1];
      if (length < 2 || offset + length > data.length) reject();
      offset += length;
    }
    reject();
  } else {
    if (data.length < 12 ||
        String.fromCharCodes(data.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(data.sublist(8, 12)) != 'WEBP') {
      reject();
    }
    var offset = 12;
    while (offset + 8 <= data.length) {
      final kind = String.fromCharCodes(data.sublist(offset, offset + 4));
      if (!const ['VP8 ', 'VP8L', 'VP8X', 'ALPH'].contains(kind)) reject();
      final size =
          data[offset + 4] +
          (data[offset + 5] << 8) +
          (data[offset + 6] << 16) +
          (data[offset + 7] << 24);
      if (size < 0 || offset + 8 + size > data.length) reject();
      offset += 8 + size + (size % 2);
    }
    if (offset != data.length) reject();
  }
}
