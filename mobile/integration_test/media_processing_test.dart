import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import '../test/features/media/orientation_fixtures.dart';

/// Synthetic native codec test. Host runs with --no-uninstall; no real photos.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'all eight EXIF orientations become clean upright private copies',
    (tester) async {
      final vault = MediaVault(NativeDatabase.memory());
      addTearDown(vault.close);
      final source = await Directory.systemTemp.createTemp(
        'media-orientation-fixture-',
      );
      addTearDown(() => source.delete(recursive: true));
      final base = Directory(
        '${(await getApplicationSupportDirectory()).path}/private-media',
      );
      await base.create(recursive: true);
      final privateRoot = await base.createTemp('native-fixture-');
      addTearDown(() => privateRoot.delete(recursive: true));
      var requests = 0;
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests++;
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.cancel,
              ),
            );
          },
        ),
      );
      final repository = MediaRepository(
        vault: vault,
        api: ApiClient(dio),
        context: () => const MediaOwnerContext(
          ownerId: 'guest',
          cloudAllowed: false,
          sessionEpoch: 1,
        ),
        files: MediaFiles(root: () async => privateRoot),
        processor: const AndroidMediaProcessor(),
        picker: ImagePicker(),
      );
      addTearDown(repository.dispose);
      // Direct synthetic probe isolates channel and publication stages.
      final probeDirectory = await repository.files.assetDirectory(
        '00000000-0000-4000-8000-000000000000',
      );
      final probeInput = File('${probeDirectory.path}/probe.jpg');
      await probeInput.writeAsBytes(orientationFixture(1));
      final probe = await const AndroidMediaProcessor().process(
        probeInput.path,
        '${probeDirectory.path}/probe-output',
        MediaPurpose.fish,
        MediaQualityMode.normal,
      );
      if (probe.processed.mime == 'image/jpeg') {
        final bytes = await File(probe.processed.path).readAsBytes();
        final markers = <int>[];
        var offset = 2;
        while (offset + 3 < bytes.length && bytes[offset] == 255) {
          final marker = bytes[offset + 1];
          markers.add(marker);
          if (marker == 218 || marker == 217) break;
          offset += 2 + bytes[offset + 2] * 256 + bytes[offset + 3];
        }
        // Synthetic container marker numbers contain no private metadata.
        // ignore: avoid_print
        print('MEDIA_SYNTHETIC_JPEG_MARKERS=$markers');
      }
      await verifyCleanImage(File(probe.processed.path), probe.processed.mime);
      await repository.files.commitOutput(
        '00000000-0000-4000-8000-000000000000',
        'probe',
        'processed',
        probe.processed,
      );
      final clock = Stopwatch()..start();
      for (var orientation = 1; orientation <= 8; orientation++) {
        final file = File('${source.path}/$orientation.jpg');
        await file.writeAsBytes(orientationFixture(orientation));
        final id = await repository.importPicked(
          'guest',
          MediaPurpose.fish,
          XFile(file.path),
        );
        final asset = await repository.read('guest', id);
        expect(
          asset!.state,
          MediaAssetState.ready,
          reason: 'EXIF orientation $orientation',
        );
        expect(asset.originalPath, isNotNull);
        final processed = await repository.files.resolve(asset.processed!.path);
        await verifyCleanImage(processed, asset.processed!.mime);
        final codec = await ui.instantiateImageCodec(
          await processed.readAsBytes(),
        );
        final frame = await codec.getNextFrame();
        final image = frame.image;
        expect(image.width, 120);
        expect(image.height, 80);
        final data = (await image.toByteData())!;
        List<int> pixel(int x, int y) => [
          for (var channel = 0; channel < 3; channel++)
            data.getUint8((y * image.width + x) * 4 + channel),
        ];
        final red = pixel(25, 15);
        final green = pixel(95, 15);
        final blue = pixel(25, 65);
        final yellow = pixel(95, 65);
        expect(red[0], greaterThan(red[1] + 80));
        expect(green[1], greaterThan(green[0] + 80));
        expect(blue[2], greaterThan(blue[0] + 80));
        expect(yellow[0], greaterThan(yellow[2] + 80));
        expect(yellow[1], greaterThan(yellow[2] + 80));
        image.dispose();
        codec.dispose();
        expect(file.existsSync(), isTrue);
      }
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const ui.Rect.fromLTWH(0, 0, 32, 32),
        ui.Paint()..color = const ui.Color(0x80ff0000),
      );
      final picture = recorder.endRecording();
      final alphaImage = await picture.toImage(64, 64);
      final alphaBytes = await alphaImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      final alphaSource = File('${source.path}/alpha.png');
      await alphaSource.writeAsBytes(alphaBytes!.buffer.asUint8List());
      alphaImage.dispose();
      picture.dispose();
      final alphaPrivate = File('${probeDirectory.path}/alpha.png');
      await alphaPrivate.writeAsBytes(await alphaSource.readAsBytes());
      final alphaProbe = await const AndroidMediaProcessor().process(
        alphaPrivate.path,
        '${probeDirectory.path}/alpha-output',
        MediaPurpose.fish,
        MediaQualityMode.normal,
      );
      await verifyCleanImage(
        File(alphaProbe.processed.path),
        alphaProbe.processed.mime,
      );
      final alphaId = await repository.importPicked(
        'guest',
        MediaPurpose.fish,
        XFile(alphaSource.path),
      );
      final alphaAsset = (await repository.read('guest', alphaId))!;
      expect(alphaAsset.state, MediaAssetState.ready);
      expect(alphaAsset.processed!.mime, 'image/webp');
      await verifyCleanImage(
        await repository.files.resolve(alphaAsset.processed!.path),
        'image/webp',
      );
      final alphaCodec = await ui.instantiateImageCodec(
        await (await repository.files.resolve(alphaAsset.processed!.path))
            .readAsBytes(),
      );
      final alphaFrame = await alphaCodec.getNextFrame();
      final alphaPixels = (await alphaFrame.image.toByteData())!;
      expect(alphaPixels.getUint8((48 * 64 + 48) * 4 + 3), 0);
      expect(
        alphaPixels.getUint8((16 * 64 + 16) * 4 + 3),
        inInclusiveRange(120, 136),
      );
      alphaFrame.image.dispose();
      alphaCodec.dispose();
      await repository.setKeepOriginal('guest', false);
      final largeRecorder = ui.PictureRecorder();
      final largeCanvas = ui.Canvas(largeRecorder)
        ..drawColor(const ui.Color(0xff224466), ui.BlendMode.src);
      for (var x = 0; x < 2560; x += 160) {
        largeCanvas.drawRect(
          ui.Rect.fromLTWH(x.toDouble(), 0, 80, 1920),
          ui.Paint()..color = const ui.Color(0xffffcc44),
        );
      }
      final largePicture = largeRecorder.endRecording();
      final largeImage = await largePicture.toImage(2560, 1920);
      final largePng = await largeImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      final extraSource = File('${source.path}/compact.png');
      await extraSource.writeAsBytes(largePng!.buffer.asUint8List());
      largeImage.dispose();
      largePicture.dispose();
      final compactId = await repository.importPicked(
        'guest',
        MediaPurpose.waterbody,
        XFile(extraSource.path),
      );
      final normal = (await repository.read('guest', compactId))!;
      expect(normal.originalPath, isNull);
      expect(normal.processed!.width, 2048);
      expect(normal.processed!.height, 1536);
      expect(normal.thumbnail!.width, 320);
      expect(normal.thumbnail!.height, 240);
      await repository.prepare('guest', compactId, MediaQualityMode.compact);
      final compact = (await repository.read('guest', compactId))!;
      expect(compact.mode, MediaQualityMode.compact);
      expect(compact.processed!.width, 1600);
      expect(compact.processed!.height, 1200);
      expect(compact.thumbnail!.width, 320);
      expect(compact.thumbnail!.height, 240);
      expect(compact.processed!.bytes, greaterThan(0));
      expect(compact.originalPath, isNull);
      expect(extraSource.existsSync(), isTrue);
      clock.stop();
      expect(requests, 0);
      // Aggregate timing excludes paths, bytes, metadata and owner identity.
      // ignore: avoid_print
      print('MEDIA_SYNTHETIC_8_ORIENTATIONS_MS=${clock.elapsedMilliseconds}');
      await repository.deleteOwner('guest');
    },
  );
}
