import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'media_vault.g.dart';

/// Retained photos survive clearing the application's transient account cache.
class VaultAssets extends Table {
  TextColumn get id => text()();
  TextColumn get ownerId => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class VaultJobs extends Table {
  TextColumn get assetId => text()();
  TextColumn get ownerId => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {assetId};
}

class VaultSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(tables: [VaultAssets, VaultJobs, VaultSettings])
class MediaVault extends _$MediaVault {
  new([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'fishtactix-media-vault',
              native: const DriftNativeOptions(shareAcrossIsolates: true),
            ),
      );
  @override
  int get schemaVersion => 1;
}

final mediaVaultProvider = Provider<MediaVault>((ref) {
  final db = MediaVault();
  ref.onDispose(db.close);
  return db;
});
