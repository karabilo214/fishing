import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/media/data/local_media_references.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'media_fixture.dart';

class PausedDeletionReferences extends LocalMediaReferences {
  new(super.db, super.vault);
  final reserved = Completer<void>();
  final resume = Completer<void>();
  bool first = true;
  @override
  Future<void> reserveDeletion(String owner, String id) async {
    await super.reserveDeletion(owner, id);
    if (first) {
      first = false;
      reserved.complete();
      await resume.future;
    }
  }
}

class PausedLocalDeletionReferences extends LocalMediaReferences {
  new(super.db, super.vault);
  final entered = Completer<void>();
  final resume = Completer<void>();
  @override
  Future<bool> deleteLocal(
    String owner,
    String id,
    Future<void> Function() action, {
    bool preserveReferences = false,
  }) => super.deleteLocal(owner, id, () async {
    entered.complete();
    await resume.future;
    await action();
  }, preserveReferences: preserveReferences);
}

class PausedStatusMediaRepository extends MediaRepository {
  new(MediaRepository original, MediaOwnerContext Function() access)
    : super(
        vault: original.vault,
        api: original.api,
        context: access,
        files: original.files,
        processor: original.processor,
        picker: original.picker,
        deletionGuard: original.deletionGuard,
      );
  final entered = Completer<void>();
  final resume = Completer<void>();
  bool first = true;
  @override
  Future<Map<String, Object?>?> uploadStatus(String owner, String id) async {
    final result = await super.uploadStatus(owner, id);
    if (first) {
      first = false;
      entered.complete();
      await resume.future;
    }
    return result;
  }
}

class UploadWriteInterceptor extends QueryInterceptor {
  void Function()? onProcessing;
  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await executor.runInsert(statement, args);
    if (statement.contains('vault_jobs') &&
        args.any(
          (value) => value is String && value.contains('"state":"processing"'),
        )) {
      onProcessing?.call();
    }
    return result;
  }
}

class WaitingPicker extends ImagePicker {
  final lost = Completer<LostDataResponse>();
  final chosen = Completer<XFile?>();
  final entered = Completer<void>();
  @override
  Future<LostDataResponse> retrieveLostData() {
    entered.complete();
    return lost.future;
  }

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) {
    entered.complete();
    return chosen.future;
  }
}

class FaultyMediaFiles extends MediaFiles {
  new(Future<Directory> Function() root) : super(root: root);
  bool failDelete = false;
  void Function()? afterDelete;
  Completer<void>? copyWait;
  bool copyEntered = false;
  @override
  Future<String> copyOriginal(String id, XFile source) async {
    copyEntered = true;
    await copyWait?.future;
    if (copyWait != null) {
      throw const FileSystemException('Synthetic copy failure');
    }
    return await super.copyOriginal(id, source);
  }

  @override
  Future<void> deleteAsset(String id) async {
    if (failDelete) throw const FileSystemException('Synthetic unlink failure');
    await super.deleteAsset(id);
    afterDelete?.call();
  }
}

class FakeProcessor implements MediaProcessor {
  Completer<void>? wait;
  bool entered = false;
  @override
  Future<({ProcessedMediaFile processed, ProcessedMediaFile thumbnail})>
  process(
    String input,
    String output,
    MediaPurpose purpose,
    MediaQualityMode mode,
  ) async {
    entered = true;
    await wait?.future;
    final main = File('$output/processed.jpg');
    final thumb = File('$output/thumb.jpg');
    await main.writeAsBytes(cleanPhotoFixture());
    await thumb.writeAsBytes(cleanPhotoFixture());
    return (
      processed: ProcessedMediaFile(
        path: main.path,
        mime: 'image/jpeg',
        width: 8,
        height: 6,
        targetMet: true,
      ),
      thumbnail: ProcessedMediaFile(
        path: thumb.path,
        mime: 'image/jpeg',
        width: 8,
        height: 6,
        targetMet: true,
      ),
    );
  }
}

void main() {
  late Directory root;
  late MediaVault vault;
  late AppDatabase mainDb;
  late LocalMediaReferences references;
  late MediaRepository repository;
  late FakeProcessor processor;
  late Dio dio;
  late MediaOwnerContext access;
  late UploadWriteInterceptor writes;
  var requests = 0;
  var failUpload = false;
  var wireAllowed = true;
  Map<String, Object?> remote(FormData form) {
    final values = Map.fromEntries(form.fields);
    return {
      'id': values['id'],
      'created_at': '2026-12-02T00:00:00Z',
      'updated_at': '2026-12-02T00:00:00Z',
      'purpose': values['purpose'],
      'visibility': 'private',
      'version': '1',
      'upload_manifest': {
        'purpose': values['purpose'],
        'processed_sha256': values['processed_sha256'],
        'thumbnail_sha256': values['thumbnail_sha256'],
      },
      'variants': [
        for (final role in ['processed', 'thumbnail'])
          {
            'variant': role,
            'mime_type': 'image/jpeg',
            'bytes': '700',
            'width': 8,
            'height': 6,
            'sha256': List.filled(64, role == 'processed' ? 'a' : 'b').join(),
          },
      ],
    };
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('media-vault-test-');
    writes = UploadWriteInterceptor();
    vault = MediaVault(NativeDatabase.memory().interceptWith(writes));
    mainDb = AppDatabase(NativeDatabase.memory());
    references = LocalMediaReferences(mainDb, vault);
    processor = FakeProcessor();
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 1,
    );
    requests = 0;
    failUpload = false;
    wireAllowed = true;
    dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests++;
          if (failUpload) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              ),
            );
            return;
          }
          expect(request.path, '/media/upload');
          final form = request.data! as FormData;
          expect(form.files.map((entry) => entry.key).toSet(), {
            'processed',
            'thumbnail',
          });
          expect(
            form.fields.any((entry) => entry.key.contains('original')),
            isFalse,
          );
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 201,
              data: {'data': remote(form)},
            ),
          );
        },
      ),
    );
    repository = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: FaultyMediaFiles(() async => root),
      processor: processor,
      picker: ImagePicker(),
      canUpload: () async => wireAllowed,
      deletionGuard: references,
    );
  });
  tearDown(() async {
    repository.dispose();
    dio.close(force: true);
    await vault.close();
    await mainDb.close();
    await root.delete(recursive: true);
  });
  Future<String> add() async {
    final source = File('${root.path}/gallery-source.jpg');
    await source.writeAsBytes([
      ...cleanPhotoFixture(),
      ...utf8.encode('PRIVATE_ORIGINAL_MARKER'),
    ]);
    return await repository.importPicked(
      access.ownerId!,
      MediaPurpose.fish,
      XFile(source.path),
    );
  }

  Future<void> until(bool Function() done) async {
    for (var count = 0; count < 100 && !done(); count++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  test(
    'guest imports offline; originals default retained; upload never starts',
    () async {
      final id = await add();
      final asset = await repository.read('guest', await Future.value(id));
      expect(asset!.state, MediaAssetState.ready);
      expect(asset.originalPath, isNotNull);
      expect(
        (await repository.files.resolve(asset.originalPath!)).existsSync(),
        isTrue,
      );
      expect(File('${root.path}/gallery-source.jpg').existsSync(), isTrue);
      expect(
        asset.processed!.sha256,
        sha256.convert(cleanPhotoFixture()).toString(),
      );
      await repository.enqueueUpload('guest', id);
      expect(requests, 0);
      expect(await repository.uploadStatus('guest', id), isNull);
    },
  );
  test(
    'retention setting affects only future imports and never source gallery',
    () async {
      final first = await add();
      await repository.setKeepOriginal('guest', false);
      final second = await add();
      expect((await repository.read('guest', first))!.originalPath, isNotNull);
      expect((await repository.read('guest', second))!.originalPath, isNull);
      expect(File('${root.path}/gallery-source.jpg').existsSync(), isTrue);
    },
  );
  test(
    'cloud sends only two clean variants; canonical remote SHA stays separate',
    () async {
      const owner = '00000000-0000-4000-8000-000000000001';
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 1,
      );
      final id = await add();
      await repository.enqueueUpload(owner, id);
      await until(() => requests == 1);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final job = await repository.uploadStatus(owner, id);
      expect(job!['state'], 'synced');
      final asset = (await repository.read(owner, id))!;
      expect(
        asset.processed!.sha256,
        sha256.convert(cleanPhotoFixture()).toString(),
      );
      expect(
        ((asset.remote!['variants']! as List).first as Map)['sha256'],
        isNot(asset.processed!.sha256),
      );
    },
  );
  test(
    'transport failure keeps durable whole-file retry and original',
    () async {
      const owner = '00000000-0000-4000-8000-000000000001';
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 1,
      );
      final id = await add();
      failUpload = true;
      await repository.enqueueUpload(owner, id);
      await until(() => requests == 1);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect((await repository.uploadStatus(owner, id))!['state'], 'retry');
      expect((await repository.read(owner, id))!.originalPath, isNotNull);
      expect(
        (await repository.files.resolve(
          (await repository.read(owner, id))!.processed!.path,
        )).existsSync(),
        isTrue,
      );
    },
  );
  test(
    'late processing cannot populate another owner after logout/login ABA',
    () async {
      processor.wait = Completer<void>();
      final pending = add();
      await until(() => root.listSync().whereType<Directory>().isNotEmpty);
      access = const MediaOwnerContext(
        ownerId: null,
        cloudAllowed: false,
        sessionEpoch: 2,
      );
      repository.invalidateSession();
      access = const MediaOwnerContext(
        ownerId: 'guest',
        cloudAllowed: false,
        sessionEpoch: 3,
      );
      processor.wait!.complete();
      final id = await pending;
      final asset = await repository.read('guest', id);
      expect(asset!.processed, isNull);
      expect(asset.originalPath, isNotNull);
      expect(requests, 0);
    },
  );
  test(
    'guest transfer changes ownership only after explicit lifecycle call',
    () async {
      final id = await add();
      const owner = '00000000-0000-4000-8000-000000000001';
      await repository.transferGuestTo(owner);
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 2,
      );
      repository.invalidateSession();
      expect(await repository.hasLocalPhotos('guest'), isFalse);
      expect((await repository.read(owner, id))!.ownerId, owner);
      expect(requests, 0);
    },
  );
  test('metadata gate rejects private EXIF and WebP metadata', () async {
    final bad = File('${root.path}/metadata.jpg');
    await bad.writeAsBytes([
      255,
      216,
      255,
      225,
      0,
      8,
      69,
      120,
      105,
      102,
      0,
      0,
      255,
      218,
    ]);
    await expectLater(
      verifyCleanImage(bad, 'image/jpeg'),
      throwsFormatException,
    );
    final webp = File('${root.path}/metadata.webp');
    await webp.writeAsBytes([
      ...ascii.encode('RIFF'),
      12,
      0,
      0,
      0,
      ...ascii.encode('WEBP'),
      ...ascii.encode('EXIF'),
      0,
      0,
      0,
      0,
    ]);
    await expectLater(
      verifyCleanImage(webp, 'image/webp'),
      throwsFormatException,
    );
  });
  test(
    'owner change during processing-state persistence sends no private bytes',
    () async {
      const owner = '00000000-0000-4000-8000-000000000001';
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 1,
      );
      final id = await add();
      writes.onProcessing = () {
        writes.onProcessing = null;
        access = const MediaOwnerContext(
          ownerId: '00000000-0000-4000-8000-000000000002',
          cloudAllowed: true,
          sessionEpoch: 2,
        );
        repository.invalidateSession();
      };
      await repository.enqueueUpload(owner, id);
      await until(() => access.sessionEpoch == 2);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(requests, 0);
    },
  );
  test(
    'failed local deletion retains a hidden durable intent and can be retried',
    () async {
      final id = await add();
      final original = (await repository.read('guest', id))!.originalPath!;
      final storage = repository.files as FaultyMediaFiles;
      // Deliberately expose the storage failure seam.
      // ignore: cascade_invocations
      storage.failDelete = true;
      await expectLater(
        repository.deleteOwner('guest'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await repository.hasLocalPhotos('guest'), isTrue);
      expect(await repository.watchAll('guest').first, isEmpty);
      expect(
        (await repository.read('guest', id))!.state,
        MediaAssetState.deleting,
      );
      expect((await storage.resolve(original)).existsSync(), isTrue);
      storage.failDelete = false;
      await repository.deleteOwner('guest');
      expect(await repository.hasLocalPhotos('guest'), isFalse);
      expect(File('${root.path}/gallery-source.jpg').existsSync(), isTrue);
    },
  );
  test(
    'persistent ending latch denies every upload without sending a request',
    () async {
      const owner = '00000000-0000-4000-8000-000000000001';
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 1,
      );
      final id = await add();
      wireAllowed = false;
      await repository.enqueueUpload(owner, id);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(requests, 0);
      expect((await repository.read(owner, id))!.originalPath, isNotNull);
    },
  );

  test('deleted picker intent cannot recover a late original', () async {
    final picker = WaitingPicker();
    final pendingRepo = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: repository.files,
      processor: processor,
      picker: picker,
    );
    addTearDown(pendingRepo.dispose);
    const id = '00000000-0000-4000-8000-000000000099';
    await vault
        .into(vault.vaultSettings)
        .insertOnConflictUpdate(
          VaultSettingsCompanion.insert(
            key: 'pending_picker',
            value: jsonEncode({
              'id': id,
              'owner_id': 'guest',
              'purpose': 'fish',
              'keep_original': true,
            }),
          ),
        );
    final source = File('${root.path}/late.jpg');
    await source.writeAsBytes(cleanPhotoFixture());
    final recovering = pendingRepo.recoverPicker();
    await picker.entered.future;
    await pendingRepo.deleteOwner('guest');
    picker.lost.complete(LostDataResponse(files: [XFile(source.path)]));
    await recovering;
    expect(await pendingRepo.read('guest', id), isNull);
    expect(Directory('${root.path}/$id').existsSync(), isFalse);
  });

  test('lost picker recovery follows consented current owner', () async {
    final picker = WaitingPicker();
    final pendingRepo = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: repository.files,
      processor: processor,
      picker: picker,
    );
    addTearDown(pendingRepo.dispose);
    const id = '00000000-0000-4000-8000-000000000098';
    const account = '00000000-0000-4000-8000-000000000001';
    await vault
        .into(vault.vaultSettings)
        .insertOnConflictUpdate(
          VaultSettingsCompanion.insert(
            key: 'pending_picker',
            value: jsonEncode({
              'id': id,
              'owner_id': 'guest',
              'purpose': 'fish',
              'keep_original': true,
            }),
          ),
        );
    final source = File('${root.path}/transferred.jpg');
    await source.writeAsBytes(cleanPhotoFixture());
    final recovering = pendingRepo.recoverPicker();
    await picker.entered.future;
    await pendingRepo.transferGuestTo(account);
    access = const MediaOwnerContext(
      ownerId: account,
      cloudAllowed: true,
      sessionEpoch: 2,
    );
    picker.lost.complete(LostDataResponse(files: [XFile(source.path)]));
    await recovering;
    expect(await pendingRepo.read(account, id), isNotNull);
    final guestRows = await (vault.select(
      vault.vaultAssets,
    )..where((row) => row.ownerId.equals('guest'))).get();
    expect(guestRows, isEmpty);
    expect(requests, 0);
  });

  test('failed lost-data copy retains its durable picker intent', () async {
    final picker = WaitingPicker();
    final storage = repository.files as FaultyMediaFiles;
    // Configure synthetic copy failure independently of construction.
    // ignore: cascade_invocations
    storage.copyWait = Completer<void>()..complete();
    final pendingRepo = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: storage,
      processor: processor,
      picker: picker,
    );
    addTearDown(pendingRepo.dispose);
    const id = '00000000-0000-4000-8000-000000000097';
    await vault
        .into(vault.vaultSettings)
        .insertOnConflictUpdate(
          VaultSettingsCompanion.insert(
            key: 'pending_picker',
            value: jsonEncode({
              'id': id,
              'owner_id': 'guest',
              'purpose': 'fish',
              'keep_original': true,
            }),
          ),
        );
    final source = File('${root.path}/retry-lost.jpg');
    await source.writeAsBytes(cleanPhotoFixture());
    final recovering = pendingRepo.recoverPicker();
    await picker.entered.future;
    picker.lost.complete(LostDataResponse(files: [XFile(source.path)]));
    await recovering;
    final pending = await (vault.select(
      vault.vaultSettings,
    )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
    expect(pending, isNotNull);
    expect(
      (await pendingRepo.read('guest', id))!.state,
      MediaAssetState.failed,
    );
  });

  test('old picker completion preserves a newer pending intent', () async {
    final picker = WaitingPicker();
    final pendingRepo = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: repository.files,
      processor: processor,
      picker: picker,
    );
    addTearDown(pendingRepo.dispose);
    final picking = pendingRepo.pick(MediaPurpose.fish, ImageSource.gallery);
    await picker.entered.future;
    const newer = '{"id":"newer-owner-intent"}';
    await vault
        .into(vault.vaultSettings)
        .insertOnConflictUpdate(
          VaultSettingsCompanion.insert(key: 'pending_picker', value: newer),
        );
    picker.chosen.complete(null);
    await picking;
    final pending = await (vault.select(
      vault.vaultSettings,
    )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
    expect(pending?.value, newer);
  });

  test('failed asynchronous copy cannot resurrect a deleted asset', () async {
    final storage = repository.files as FaultyMediaFiles;
    // Configure the failure seam independently of repository construction.
    // ignore: cascade_invocations
    storage.copyWait = Completer<void>();
    final importing = add();
    while (!storage.copyEntered) {
      await Future<void>.delayed(Duration.zero);
    }
    final deleting = repository.deleteOwner('guest');
    // Let deletion establish its durable intent before failing the copy.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    storage.copyWait!.complete();
    await importing;
    await deleting;
    expect(await repository.watchAll('guest').first, isEmpty);
    expect(await repository.hasLocalPhotos('guest'), isFalse);
  });

  test('sync tombstones preserve originals without resurrection', () async {
    const owner = '00000000-0000-4000-8000-000000000001';
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    final id = await add();
    final asset = (await repository.read(owner, id))!;
    final record = remote(
      FormData.fromMap({
        'id': id,
        'purpose': 'fish',
        'processed_sha256': asset.processed!.sha256,
        'thumbnail_sha256': asset.thumbnail!.sha256,
      }),
    );
    await repository.applyRemoteMetadata(owner, id, '5', {
      ...record,
      'version': '5',
    });
    await repository.applyRemoteMetadata(owner, id, '4', {
      ...record,
      'version': '4',
    });
    expect((await repository.read(owner, id))!.remoteVersion, '5');
    await repository.applyRemoteMetadata(owner, id, '6', null);
    await repository.applyRemoteMetadata(owner, id, '7', {
      ...record,
      'version': '7',
    });
    final retained = (await repository.read(owner, id))!;
    expect(retained.remoteDeleted, isTrue);
    expect(retained.remote, isNull);
    expect(
      (await repository.files.resolve(retained.originalPath!)).existsSync(),
      isTrue,
    );
    await repository.enqueueUpload(owner, id);
    expect(requests, 0);
  });

  test('cloud deletion uses version CAS and preserves gallery files', () async {
    const owner = '00000000-0000-4000-8000-000000000001';
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    final id = await add();
    await repository.enqueueUpload(owner, id);
    for (
      var i = 0;
      i < 100 &&
          (await repository.uploadStatus(owner, id))?['state'] != 'synced';
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final record = (await repository.read(owner, id))!.remote!;
    var deleted = false;
    dio.interceptors.clear();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (request.method == 'GET') {
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: 200,
                data: {'data': record},
              ),
            );
          } else {
            expect(request.method, 'DELETE');
            expect(request.data, {'base_version': '1'});
            deleted = true;
            handler.resolve(
              Response<Object?>(requestOptions: request, statusCode: 204),
            );
          }
        },
      ),
    );
    await repository.deleteCloudPhoto(owner, id);
    await until(() => deleted);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await repository.read(owner, id), isNull);
    expect(File('${root.path}/gallery-source.jpg').existsSync(), isTrue);
  });

  test(
    'cloud cleanup preserves intent if session changes during local unlink',
    () async {
      const owner = '00000000-0000-4000-8000-000000000001';
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 1,
      );
      final id = await add();
      await repository.enqueueUpload(owner, id);
      for (
        var i = 0;
        i < 100 &&
            (await repository.uploadStatus(owner, id))?['state'] != 'synced';
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final record = (await repository.read(owner, id))!.remote!;
      var unlinked = false;
      (repository.files as FaultyMediaFiles).afterDelete = () {
        unlinked = true;
        access = const MediaOwnerContext(
          ownerId: owner,
          cloudAllowed: true,
          sessionEpoch: 2,
        );
        repository.invalidateSession();
      };
      dio.interceptors.clear();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: request.method == 'GET' ? 200 : 204,
                data: request.method == 'GET' ? {'data': record} : null,
              ),
            );
          },
        ),
      );
      await repository.deleteCloudPhoto(owner, id);
      await until(() => unlinked);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        (await repository.uploadStatus(owner, id))?['delete_requested'],
        isTrue,
      );
      expect(
        await mainDb.select(mainDb.mediaDeletionGuards).get(),
        hasLength(1),
      );
    },
  );

  test(
    'local-only cloud deletion stops after owner changes during status read',
    () async {
      const owner = '00000000-0000-4000-8000-000000000001';
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 1,
      );
      final id = await add();
      final waiting = PausedStatusMediaRepository(repository, () => access);
      repository.dispose();
      repository = waiting;
      final deletion = waiting.deleteCloudPhoto(owner, id);
      await waiting.entered.future;
      access = const MediaOwnerContext(
        ownerId: '00000000-0000-4000-8000-000000000002',
        cloudAllowed: true,
        sessionEpoch: 2,
      );
      waiting.resume.complete();
      await deletion;
      expect(await vault.select(vault.vaultAssets).get(), hasLength(1));
      expect((await root.list().toList()).whereType<Directory>(), isNotEmpty);
    },
  );

  test(
    'local deletion waiting for writer lock stops after same-account reentry',
    () async {
      final id = await add();
      final guard = PausedLocalDeletionReferences(mainDb, vault);
      final original = repository;
      repository = MediaRepository(
        vault: vault,
        api: original.api,
        context: () => access,
        files: original.files,
        processor: processor,
        picker: ImagePicker(),
        deletionGuard: guard,
      );
      original.dispose();
      final deletion = repository.deleteLocalPhoto('guest', id);
      await guard.entered.future;
      access = const MediaOwnerContext(
        ownerId: 'guest',
        cloudAllowed: false,
        sessionEpoch: 2,
      );
      guard.resume.complete();
      await deletion;
      expect(await repository.read('guest', id), isNotNull);
    },
  );

  test('stale deletion cannot clear a new session reservation', () async {
    const owner = '00000000-0000-4000-8000-000000000001';
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    final id = await add();
    await repository.enqueueUpload(owner, id);
    for (
      var i = 0;
      i < 100 &&
          (await repository.uploadStatus(owner, id))?['state'] != 'synced';
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final oldFiles = repository.files;
    repository.dispose();
    final paused = PausedDeletionReferences(mainDb, vault);
    repository = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: oldFiles,
      processor: processor,
      picker: ImagePicker(),
      canUpload: () async => false,
      deletionGuard: paused,
    );
    final stale = repository.deleteCloudPhoto(owner, id);
    await paused.reserved.future;
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 2,
    );
    await repository.deleteCloudPhoto(owner, id);
    paused.resume.complete();
    await stale;
    expect(await mainDb.select(mainDb.mediaDeletionGuards).get(), hasLength(1));
    expect(
      (await repository.uploadStatus(owner, id))?['delete_requested'],
      isTrue,
    );
  });

  test('local removal during cloud deletion retains its reservation '
      'until remote acknowledgement', () async {
    const owner = '00000000-0000-4000-8000-000000000001';
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    final id = await add();
    await repository.enqueueUpload(owner, id);
    for (
      var i = 0;
      i < 100 &&
          (await repository.uploadStatus(owner, id))?['state'] != 'synced';
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final record = (await repository.read(owner, id))!.remote!;
    final entered = Completer<void>();
    final release = Completer<void>();
    var remoteDeleted = false;
    dio.interceptors.clear();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          if (request.method == 'GET') {
            if (remoteDeleted) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.badResponse,
                  response: Response<Object?>(
                    requestOptions: request,
                    statusCode: 404,
                  ),
                ),
              );
            } else {
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  statusCode: 200,
                  data: {'data': record},
                ),
              );
            }
          } else {
            entered.complete();
            await release.future;
            remoteDeleted = true;
            handler.resolve(
              Response<Object?>(requestOptions: request, statusCode: 204),
            );
          }
        },
      ),
    );
    await repository.deleteCloudPhoto(owner, id);
    await entered.future;
    expect(await references.pendingIds(owner), contains(id));
    await repository.deleteLocalPhoto(owner, id);
    expect(
      (await repository.uploadStatus(owner, id))?['delete_requested'],
      isTrue,
    );
    expect(await references.pendingIds(owner), contains(id));
    release.complete();
    for (var i = 0; i < 100; i++) {
      await repository.uploadPending();
      if (await repository.uploadStatus(owner, id) == null) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(remoteDeleted, isTrue);
    expect(await repository.uploadStatus(owner, id), isNull);
    expect(await references.pendingIds(owner), isEmpty);
    expect(File('${root.path}/gallery-source.jpg').existsSync(), isTrue);
  });
}
