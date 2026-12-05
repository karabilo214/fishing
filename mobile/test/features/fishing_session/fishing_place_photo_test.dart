// Synthetic camera/files and memory databases only; no upload or AI calls.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_camera_capture.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_place_photo_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/local_media_references.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../media/media_fixture.dart';
import '../media/media_repository_test.dart' show FakeProcessor;

String key(int n) => '10000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

class PlacePicker extends ImagePicker {
  XFile? file;
  bool cancel = false;
  bool fail = false;
  Completer<void>? entered;
  Completer<void>? release;
  final sources = <ImageSource>[];
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    sources.add(source);
    entered?.complete();
    await release?.future;
    if (fail) throw const FormatException('Synthetic camera failure.');
    return cancel ? null : file;
  }
}

class PlaceCommitInterceptor extends QueryInterceptor {
  void Function()? onPhoto;
  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await executor.runInsert(statement, args);
    if (statement.contains('fishing_place_photos')) onPhoto?.call();
    return result;
  }
}

class PlaceFiles extends MediaFiles {
  new(Future<Directory> Function() root) : super(root: root);
  Future<void> Function()? beforeResolve;
  @override
  Future<File> resolve(String path) async {
    final file = await super.resolve(path);
    final pause = beforeResolve;
    beforeResolve = null;
    await pause?.call();
    return file;
  }
}

void main() {
  late AppDatabase db;
  late PlaceCommitInterceptor commits;
  late PlaceFiles files;
  late MediaVault vault;
  late Directory directory;
  late MediaRepository media;
  late LocalMediaReferences refs;
  late FishingSessionRepository sessions;
  late FishingPlacePhotoRepository photos;
  late PlacePicker picker;
  late MediaOwnerContext access;
  late DateTime now;
  late Dio dio;
  var network = 0;
  setUp(() async {
    commits = PlaceCommitInterceptor();
    db = AppDatabase(NativeDatabase.memory().interceptWith(commits));
    vault = MediaVault(NativeDatabase.memory());
    directory = Directory.systemTemp.createTempSync('place-photo-fixture-');
    now = DateTime.utc(2026, 12, 3, 12);
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 1,
    );
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    refs = LocalMediaReferences(db, vault);
    picker = PlacePicker();
    final file = File('${directory.path}/synthetic-source.jpg');
    await file.writeAsBytes(cleanPhotoFixture());
    picker.file = XFile(file.path);
    dio = Dio();
    network = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          network++;
          handler.reject(
            DioException(
              requestOptions: request,
              type: DioExceptionType.cancel,
            ),
          );
        },
      ),
    );
    files = PlaceFiles(() async => directory);
    media = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: files,
      processor: FakeProcessor(),
      picker: picker,
      deletionGuard: refs,
    );
    sessions = FishingSessionRepository(
      db,
      isOwner: (owner) => owner == access.ownerId,
      epoch: () => access.sessionEpoch,
      clock: () => now,
    );
    photos = FishingPlacePhotoRepository(
      db,
      sessions: sessions,
      media: () => media,
      isOwner: (owner) => owner == access.ownerId,
      epoch: () => access.sessionEpoch,
      validatePhoto: (owner, id) async {
        final asset = (await refs.validateNewAttachments(owner, [id])).single;
        return CatchPhotoBinding(
          mediaId: id,
          localProcessedSha256: asset.processed!.sha256,
        );
      },
    );
  });
  tearDown(() async {
    photos.dispose();
    sessions.dispose();
    media.dispose();
    dio.close(force: true);
    await db.close();
    await vault.close();
    directory.deleteSync(recursive: true);
  });
  test('cancel and camera error create no session or link', () async {
    picker.cancel = true;
    expect(
      (await photos.captureAndStart('guest')).status,
      FishingPlacePhotoStatus.cancelled,
    );
    picker
      ..cancel = false
      ..fail = true;
    expect(
      (await photos.captureAndStart('guest')).status,
      FishingPlacePhotoStatus.unavailable,
    );
    expect(await db.select(db.fishingSessions).get(), isEmpty);
    expect(await db.select(db.fishingPlacePhotos).get(), isEmpty);
    expect(network, 0);
  });
  test('camera creates one photo-context session without fake name GPS or UUID in snapshot; next capture resumes', () async {
    final first = await photos.captureAndStart('guest');
    expect(first.status, FishingPlacePhotoStatus.captured);
    final session = first.session!;
    expect(session.input.placeName, isNull);
    expect(session.input.point, isNull);
    expect(session.input.waterbodyId, isNull);
    expect(session.input.photoContext, isTrue);
    expect(
      jsonEncode(session.input.toJson()),
      isNot(contains(first.photo!.mediaId)),
    );
    expect(
      jsonEncode(session.initialSnapshot.toJson()),
      isNot(contains(first.photo!.mediaId)),
    );
    expect(
      (await sessions.watchById('guest', session.id).first)!.input.photoContext,
      isTrue,
    );
    final second = await photos.captureAndStart('guest');
    expect(second.session!.id, session.id);
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
    expect(await photos.watchPhotos('guest', session.id).first, hasLength(2));
    expect(picker.sources, [ImageSource.camera, ImageSource.camera]);
    expect(network, 0);
  });
  test('generic forged photo marker and no-op privileged writer cannot create an empty session', () async {
    expect(
      await sessions.startOrResume(
        'guest',
        FishingStartInput(photoContext: true),
      ),
      isNull,
    );
    final receipt = (await media.captureWaterbodyPhoto())!;
    expect(
      await sessions.startOrResumeWithPlacePhoto(
        'guest',
        FishingStartInput(placePhotoId: receipt.mediaId),
        receipt: receipt,
        media: media,
        writePhoto: (_) async {},
      ),
      isNull,
    );
    expect(await db.select(db.fishingSessions).get(), isEmpty);
    expect(await db.select(db.fishingPlacePhotos).get(), isEmpty);
  });
  test(
    'a calibrated photo keeps the exposure private and bound to its image',
    () async {
      final source = File(picker.file!.path);
      final pose = FishingCameraPose.fromJson({
        'exposure_ms': now.millisecondsSinceEpoch,
        'latitude': 61.234567,
        'longitude': 24.765432,
        'position_error_m': 3.0,
        'attitude_error_rad': .02,
        'camera_height_m': 4.5,
        'right': [1, 0, 0],
        'up': [0, 0, 1],
        'forward': [0, 1, 0],
        'focal_x': .8,
        'focal_y': 1.0,
        'center_x': .5,
        'center_y': .5,
      });
      final capture = await photos.captureAndStart(
        'guest',
        nativeCapture: () async =>
            FishingCameraCapture(image: picker.file!, pose: pose),
      );
      expect(capture.status, FishingPlacePhotoStatus.captured);
      final photo = capture.photo!;
      final row = (await db.select(db.fishingCameraPoses).get()).single;
      expect(row.photoId, photo.id);
      final payload = jsonDecode(row.payload) as Map<String, Object?>;
      expect(payload['photo_sha256'], photo.localProcessedSha256);
      expect(FishingCameraPose.fromJson(payload).latitude, pose.latitude);
      expect(FishingCameraPose.fromJson(payload).cameraHeightM, 4.5);
      expect(
        FishingCameraPose.fromJson({...payload}..remove('camera_height_m'))
            .cameraHeightM,
        1.8,
      );
      for (final height in [.5, 5.0]) {
        expect(
          FishingCameraPose.fromJson({...payload, 'camera_height_m': height})
              .cameraHeightM,
          height,
        );
      }
      for (final height in [0, 5.5, 1.8, double.nan]) {
        expect(
          () => FishingCameraPose.fromJson({
            ...payload,
            'camera_height_m': height,
          }),
          throwsFormatException,
        );
      }
      final link = (await db.select(db.fishingPlacePhotos).get()).single;
      expect(link.payload, isNot(contains('61.234567')));
      expect(link.payload, isNot(contains('camera_height_m')));
      expect(
        (await db.select(db.fishingSyncRecords).get())
            .map((r) => r.payload)
            .join(),
        isNot(contains('61.234567')),
      );
      expect(source.existsSync(), isFalse);
      expect(network, 0);
    },
  );
  test('late camera owner or epoch change cannot start or attach', () async {
    picker
      ..entered = Completer<void>()
      ..release = Completer<void>();
    final capture = photos.captureAndStart('guest');
    await picker.entered!.future;
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 2,
    );
    media.invalidateSession();
    picker.release!.complete();
    expect((await capture).status, FishingPlacePhotoStatus.unavailable);
    expect(await db.select(db.fishingSessions).get(), isEmpty);
    expect(await db.select(db.fishingPlacePhotos).get(), isEmpty);
  });
  test(
    'epoch change after photo INSERT rolls back both the new session and link',
    () async {
      commits.onPhoto = () {
        access = const MediaOwnerContext(
          ownerId: 'guest',
          cloudAllowed: false,
          sessionEpoch: 2,
        );
        media.invalidateSession();
      };
      expect(
        (await photos.captureAndStart('guest')).status,
        FishingPlacePhotoStatus.unavailable,
      );
      expect(await db.select(db.fishingSessions).get(), isEmpty);
      expect(await db.select(db.fishingPlacePhotos).get(), isEmpty);
      expect(await vault.select(vault.vaultAssets).get(), hasLength(1));
    },
  );
  test('local preview returns no old bytes when owner epoch changes during file resolution', () async {
    final result = await photos.captureAndStart('guest');
    final entered = Completer<void>();
    final release = Completer<void>();
    files.beforeResolve = () async {
      entered.complete();
      await release.future;
    };
    final reading = photos.readLocalImage('guest', result.photo!.id);
    await entered.future;
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 2,
    );
    media.invalidateSession();
    release.complete();
    expect(await reading, isNull);
    expect(network, 0);
  });
  test('gallery never starts a session and a consumed camera receipt cannot start another', () async {
    final id = await media.importPicked(
      'guest',
      MediaPurpose.gallery,
      picker.file!,
    );
    expect(
      (await photos.attachExisting('guest', key(99), mediaId: id)).status,
      FishingPlacePhotoStatus.unavailable,
    );
    expect(await db.select(db.fishingSessions).get(), isEmpty);
    final receipt = (await media.captureWaterbodyPhoto())!;
    final first = await photos.captureAndStart(
      'guest',
      capture: () async => receipt,
    );
    expect(first.status, FishingPlacePhotoStatus.captured);
    await sessions.complete('guest', first.session!.id);
    expect(
      (await photos.captureAndStart(
        'guest',
        capture: () async => receipt,
      )).status,
      FishingPlacePhotoStatus.referencesUnavailable,
    );
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
  });
  test('reader verifies only local processed bytes and stale owner pending delete corruption return unavailable', () async {
    final result = await photos.captureAndStart('guest');
    final photo = result.photo!;
    expect(await photos.readLocalImage('guest', photo.id), cleanPhotoFixture());
    await refs.reserveDeletion('guest', photo.mediaId);
    expect(await photos.readLocalImage('guest', photo.id), isNull);
    await refs.finishDeletion('guest', photo.mediaId);
    final asset = (await media.read('guest', photo.mediaId))!;
    final file = await media.files.resolve(asset.processed!.path);
    await file.writeAsBytes([0, 1, 2]);
    expect(await photos.readLocalImage('guest', photo.id), isNull);
    access = MediaOwnerContext(
      ownerId: key(90),
      cloudAllowed: true,
      sessionEpoch: 2,
    );
    expect(await photos.readLocalImage('guest', photo.id), isNull);
    expect(network, 0);
  });
  test('preview stays loaded through unrelated writes and hides on deletion reservation', () async {
    final result = await photos.captureAndStart('guest');
    final photo = result.photo!;
    final unrelated = await media.importPicked(
      'guest',
      MediaPurpose.gallery,
      picker.file!,
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaVaultProvider.overrideWithValue(vault),
        mediaOwnerContextProvider.overrideWithValue(access),
        mediaRepositoryProvider.overrideWithValue(media),
        fishingPlacePhotoRepositoryProvider.overrideWithValue(photos),
      ],
    );
    addTearDown(container.dispose);
    final preview = fishingPlaceImageProvider((
      owner: 'guest',
      photoId: photo.id,
      thumbnail: false,
    ));
    final hidden = Completer<void>();
    var reloads = 0;
    container.listen(preview, (previous, next) {
      if (previous?.hasValue == true && next.isLoading) reloads++;
      if (next.asData?.value == null &&
          next is AsyncData &&
          !hidden.isCompleted) {
        hidden.complete();
      }
    });
    expect(await container.read(preview.future), cleanPhotoFixture());
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'pull_cursor', value: '10'));
    await refs.reserveDeletion('guest', unrelated);
    await media.importPicked('guest', MediaPurpose.gallery, picker.file!);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(reloads, 0);
    expect(container.read(preview).asData?.value, cleanPhotoFixture());
    await refs.reserveDeletion('guest', photo.mediaId);
    await hidden.future.timeout(const Duration(seconds: 2));
    expect(container.read(preview).asData?.value, isNull);
  });
  test(
    'unlink uses CAS and never deletes media or invalidates photo-only session',
    () async {
      final result = await photos.captureAndStart('guest');
      final photo = result.photo!;
      expect(
        (await photos.deleteLink(
          'guest',
          photo.sessionId,
          photo.id,
          baseVersion: 99,
        )).status,
        FishingPlacePhotoStatus.conflict,
      );
      expect(
        (await photos.deleteLink(
          'guest',
          photo.sessionId,
          photo.id,
          baseVersion: 1,
        )).status,
        FishingPlacePhotoStatus.captured,
      );
      expect(await photos.watchPhotos('guest', photo.sessionId).first, isEmpty);
      expect(await media.read('guest', photo.mediaId), isNotNull);
      expect(
        await sessions.watchById('guest', photo.sessionId).first,
        isNotNull,
      );
      expect(await db.select(db.fishingPlacePhotos).get(), hasLength(1));
    },
  );
  test('place reference protects a shared tackle photo from delete intent and local cleanup', () async {
    final result = await photos.captureAndStart('guest');
    final id = result.photo!.mediaId;
    final tackle = TackleRepository(
      db,
      isOwner: (o) => o == access.ownerId,
      epoch: () => access.sessionEpoch,
    );
    await tackle.create(
      TackleItem(
        id: key(30),
        ownerId: 'guest',
        data: {
          'category': 'other',
          'name': 'Synthetic',
          'photo_ids': [id],
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      ),
    );
    expect(await refs.usedIds('guest'), contains(id));
    await tackle.delete('guest', key(30), deletePhotos: true);
    final intents = await db.select(db.tackleMediaIntents).get();
    for (final intent in intents) {
      expect(jsonDecode(intent.photoIds) as List, isNot(contains(id)));
    }
    await media.deleteLocalPhoto('guest', id, preserveReferences: true);
    expect((await media.read('guest', id))!.processed, isNotNull);
  });
  test('guest transfer retains photo links and local owner isolation across logout; discard never erases account links', () async {
    final result = await photos.captureAndStart('guest');
    final account = key(90);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': account}),
          ),
        );
    await FishingSessionsGuestData(db).transferTo(account);
    await media.transferGuestTo(account);
    access = MediaOwnerContext(
      ownerId: account,
      cloudAllowed: true,
      sessionEpoch: 2,
    );
    final links = await photos.watchPhotos(account, result.session!.id).first;
    expect(links.single.ownerId, account);
    expect(links.single.version, 2);
    await db.clearAll();
    expect(
      await photos.watchPhotos(account, result.session!.id).first,
      isEmpty,
    );
    expect(await db.select(db.fishingPlacePhotos).get(), hasLength(1));
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': account}),
          ),
        );
    expect(
      await photos.watchPhotos(account, result.session!.id).first,
      hasLength(1),
    );
    await FishingSessionsGuestData(db).discard();
    expect(await db.select(db.fishingPlacePhotos).get(), hasLength(1));
  });
}
