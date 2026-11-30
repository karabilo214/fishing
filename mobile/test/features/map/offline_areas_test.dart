import 'package:fishtactix/features/map/data/offline_maps.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/offline_area.dart';
import 'package:fishtactix/features/map/presentation/offline_areas_controller.dart';
import 'package:fishtactix/features/map/presentation/offline_areas_sheet.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const world = GeoBounds(south: -85, west: -180, north: 85, east: 180);

/// About a lake-sized view (~4 × 3 km).
const lake = GeoBounds(south: 61.98, west: 27.02, north: 62.01, east: 27.10);

/// Scripted map library: emits the given events for a download.
class FakeOfflineMaps implements OfflineMaps {
  final List<OfflineArea> stored = [];
  final List<int> deleted = [];
  List<AreaDownloadEvent> script = const [AreaDownloadDone()];
  int downloads = 0;
  ({int maxTiles, int maxParallel})? limits;

  @override
  Future<void> configure({
    required int maxTiles,
    required int maxParallel,
  }) async => limits = (maxTiles: maxTiles, maxParallel: maxParallel);

  @override
  Future<List<OfflineArea>> list() async => List.of(stored);

  @override
  Future<int> download({
    required String styleUrl,
    required String basemapId,
    required GeoBounds bounds,
    required ZoomRange zooms,
    required DateTime createdAt,
    required void Function(AreaDownloadEvent event) onEvent,
  }) async {
    final id = ++downloads;
    stored.add(
      OfflineArea(
        id: id,
        basemapId: basemapId,
        bounds: bounds,
        zooms: zooms,
        createdAt: createdAt,
        bytes: 2 * 1024 * 1024,
        complete: true,
      ),
    );
    script.forEach(onEvent);
    return id;
  }

  @override
  Future<void> delete(int id) async {
    deleted.add(id);
    stored.removeWhere((a) => a.id == id);
  }
}

void main() {
  group('tiles', () {
    test('counts Web Mercator tiles per zoom', () {
      expect(tileCount(world, const ZoomRange(0, 0)), 1);
      expect(tileCount(world, const ZoomRange(0, 2)), 1 + 4 + 16);
      // A lake view down to the most detailed tiles stays small.
      final n = tileCount(lake, ZoomRange.around(12));
      expect(n, greaterThan(10));
      expect(n, lessThan(100));
    });

    test('an area reaches the most detailed tiles from a bit wider', () {
      final zooms = ZoomRange.around(12.7);
      expect((zooms.min, zooms.max), (10.0, 14.0));
      expect(ZoomRange.around(1).min, 0);
      expect(ZoomRange.around(17).min, 14, reason: 'never above max');
    });
  });

  group('controller', () {
    late FakeOfflineMaps maps;
    late ProviderContainer container;
    const basemap = Basemap.fallback;

    setUp(() {
      maps = FakeOfflineMaps();
      container = ProviderContainer(
        overrides: [offlineMapsProvider.overrideWithValue(maps)],
      );
    });

    tearDown(() => container.dispose());

    OfflineAreasController controller() =>
        container.read(offlineAreasControllerProvider.notifier);
    OfflineAreasState state() => container.read(offlineAreasControllerProvider);

    test('saves an area within the provider limits', () async {
      maps.script = const [AreaDownloadProgress(50, 1024), AreaDownloadDone()];
      await controller().save(basemap, lake, 12);

      expect(maps.limits, (maxTiles: 3000, maxParallel: 4));
      expect(state().areas, hasLength(1));
      expect(state().error, isNull);
      expect(state().downloading, isFalse);
    });

    test('refuses an area over the tile limit before any download', () async {
      await controller().save(basemap, world, 3);

      expect(maps.downloads, 0);
      expect(state().error, OfflineAreaError.tooManyTiles);
    });

    test('stops and removes an area over the size limit', () async {
      maps.script = const [
        AreaDownloadProgress(10, 1024),
        AreaDownloadProgress(60, 52428800 + 1),
        AreaDownloadDone(),
      ];
      await controller().save(basemap, lake, 12);

      expect(maps.deleted, [1]);
      expect(state().areas, isEmpty);
      expect(state().error, OfflineAreaError.tooManyBytes);
    });

    test('a failed download leaves no partial area', () async {
      maps.script = const [
        AreaDownloadProgress(10, 1024),
        AreaDownloadFailed(tooManyTiles: false),
      ];
      await controller().save(basemap, lake, 12);

      expect(maps.deleted, [1]);
      expect(state().error, OfflineAreaError.failed);
    });

    test('lists only areas of the current base map', () async {
      maps.stored.add(
        OfflineArea(
          id: 9,
          basemapId: 'other',
          bounds: lake,
          zooms: const ZoomRange(10, 14),
          createdAt: DateTime.utc(2026),
          bytes: 1,
          complete: true,
        ),
      );
      await controller().load(basemap);
      expect(state().areas, isEmpty);
    });
  });

  group('sheet', () {
    Future<FakeOfflineMaps> show(WidgetTester tester, GeoBounds visible) async {
      final maps = FakeOfflineMaps();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [offlineMapsProvider.overrideWithValue(maps)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: OfflineAreasSheet(
                basemap: Basemap.fallback,
                visible: visible,
                zoom: visible == world ? 3 : 12,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return maps;
    }

    testWidgets('saves the visible area and lists it', (tester) async {
      await show(tester, lake);
      expect(find.text('No saved areas yet'), findsOneWidget);
      expect(find.textContaining('Up to 3,000 tiles'), findsOneWidget);

      await tester.tap(find.text('Save visible area'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Area of'), findsOneWidget);
      expect(find.text('2 MB'), findsOneWidget);
    });

    testWidgets('a too large view cannot be saved and says why', (
      tester,
    ) async {
      await show(tester, world);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
      expect(find.text('The area is too large: zoom in'), findsOneWidget);
    });
  });
}
