import 'dart:io';

import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:flutter_test/flutter_test.dart';

import 'media_fixture.dart';

void main() {
  test(
    'canonical asset alias is accepted but outside output is rejected',
    () async {
      final temporary = Directory.systemTemp.createTempSync('media-path-test-');
      addTearDown(() => temporary.deleteSync(recursive: true));
      final actual = Directory('${temporary.path}/actual')..createSync();
      final alias = Link('${temporary.path}/alias')..createSync(actual.path);
      final files = MediaFiles(root: () async => Directory(alias.path));
      const id = '00000000-0000-4000-8000-000000000000';
      final directory = await files.assetDirectory(id);
      final canonical = await directory.resolveSymbolicLinks();
      final output = File('$canonical/processed.part');
      await output.writeAsBytes(cleanPhotoFixture());
      ProcessedMediaFile descriptor(String path) => ProcessedMediaFile(
        path: path,
        mime: 'image/jpeg',
        width: 8,
        height: 6,
        targetMet: true,
      );
      final manifest = await files.commitOutput(
        id,
        'normal',
        'processed',
        descriptor(output.path),
      );
      expect((await files.resolve(manifest.path)).existsSync(), isTrue);
      final outside = File('${temporary.path}/outside.jpg');
      await outside.writeAsBytes(cleanPhotoFixture());
      await expectLater(
        files.commitOutput(id, 'normal', 'processed', descriptor(outside.path)),
        throwsFormatException,
      );
      expect(outside.existsSync(), isTrue);
    },
  );
}
