import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/tackle/domain/tackle_category_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final tackleCategoryRepositoryProvider = Provider<TackleCategoryRepository>((
  ref,
) {
  final repo = TackleCategoryRepository(
    ref.watch(appDatabaseProvider),
    () => ref.read(apiClientProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});
final tackleCategoryCatalogProvider = StreamProvider<TackleCategoryCatalog?>(
  (ref) => ref.watch(tackleCategoryRepositoryProvider).watch(),
);

class TackleCategoryRepository {
  new(this.db, this.api);
  final AppDatabase db;
  final ApiClient Function() api;
  bool _closed = false;
  bool _busy = false;
  void dispose() => _closed = true;
  Stream<TackleCategoryCatalog?> watch() =>
      (db.select(
        db.tackleCategoryCatalogs,
      )..where((t) => t.key.equals('active'))).watchSingleOrNull().map(
        (row) => row == null
            ? null
            : TackleCategoryCatalog(
                jsonDecode(row.payload) as Map<String, Object?>,
              ),
      );

  /// Free public refresh. A failed or malformed response keeps the old
  /// snapshot.
  Future<void> refresh() async {
    if (_closed || _busy) return;
    _busy = true;
    try {
      final response = await api().get('/tackle/category-catalog');
      final data = response['data'];
      if (data is! Map<String, Object?>) {
        throw const FormatException('Invalid category catalogue.');
      }
      final parsed = TackleCategoryCatalog(data);
      if (_closed) return;
      await db.transaction(() async {
        if (_closed) return;
        // A legacy seed fallback must not erase a previously published offline
        // snapshot.
        final previous = await (db.select(
          db.tackleCategoryCatalogs,
        )..where((t) => t.key.equals('active'))).getSingleOrNull();
        if (parsed.version == null &&
            previous != null &&
            TackleCategoryCatalog(
                  jsonDecode(previous.payload) as Map<String, Object?>,
                ).version !=
                null) {
          return;
        }
        await db
            .into(db.tackleCategoryCatalogs)
            .insertOnConflictUpdate(
              TackleCategoryCatalogsCompanion.insert(
                key: 'active',
                payload: jsonEncode(parsed.data),
                fetchedAt: DateTime.now().toUtc(),
              ),
            );
      });
    } on Object {
      // Public cache refresh failure does not change private inventory or
      // trigger retries.
    } finally {
      _busy = false;
    }
  }
}
