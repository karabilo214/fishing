import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

class ReliefMapStyle {
  const new(this.boundary, this.deeper, this.shallower, this.halo);
  factory fromTheme(ThemeData theme) => ReliefMapStyle(
    hex(theme.colorScheme.onSurface),
    hex(theme.colorScheme.primary),
    hex(theme.extension<AppColors>()!.warning),
    hex(theme.colorScheme.surface),
  );
  final String boundary;
  final String deeper;
  final String shallower;
  final String halo;
  String get key => '$boundary/$deeper/$shallower/$halo';
  static String hex(Color value) =>
      '#${(value.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
}

/// A testable surface that does not require launching a native map.
abstract interface class ReliefMapSurface {
  Future<void> clear();
  Future<void> source(Map<String, Object?> collection);
  Future<void> fills(ReliefMapStyle style);
  Future<void> halo(ReliefMapStyle style);
  Future<void> boundaries(ReliefMapStyle style);
  Future<void> deeper(ReliefMapStyle style);
  Future<void> shallower(ReliefMapStyle style);
}

/// Serializes platform calls and discards obsolete selections.
class ReliefMapLayer {
  new(this.surface);
  final ReliefMapSurface surface;
  Future<void> _tail = Future.value();
  int _generation = 0;
  bool _disposed = false;
  String? _drawn;

  Future<void> update(
    ReliefMapView? view,
    ReliefMapStyle style, {
    bool force = false,
  }) {
    final generation = ++_generation;
    final key = view?.hasFeatures == true
        ? '${view!.key}/${style.key}'
        : 'empty';
    final result = _tail.then((_) async {
      if (_disposed || generation != _generation) return;
      if (!force && _drawn == key) return;
      _drawn = null;
      await surface.clear();
      if (_disposed || generation != _generation || view?.hasFeatures != true) {
        _drawn = 'empty';
        return;
      }
      final steps = <Future<void> Function()>[
        () => surface.source(view!.collection),
        () => surface.fills(style),
        () => surface.halo(style),
        () => surface.boundaries(style),
        () => surface.deeper(style),
        () => surface.shallower(style),
      ];
      for (final step in steps) {
        if (_disposed || generation != _generation) {
          if (!_disposed) await surface.clear();
          return;
        }
        await step();
      }
      if (_disposed || generation != _generation) {
        if (!_disposed) await surface.clear();
        return;
      }
      _drawn = key;
    });
    _tail = result.catchError((Object error) async {
      _drawn = null;
      if (!_disposed) {
        try {
          await surface.clear();
        } on Object {
          /* A lost style has no drawable layer. */
        }
      }
    });
    return result;
  }

  void invalidate() {
    _generation++;
    _drawn = null;
  }

  void dispose() {
    _disposed = true;
    _generation++;
  }
}

class MapLibreReliefSurface implements ReliefMapSurface {
  const new(this.controller);
  final MapLibreMapController controller;
  static const sourceId = 'measured-relief';
  static const layerIds = [
    'measured-relief-fills',
    'measured-relief-halo',
    'measured-relief-boundaries',
    'measured-relief-deeper',
    'measured-relief-shallower',
    'measured-relief-profile-points',
  ];
  static List<Object> filter(String type) => [
    '==',
    ['get', 'relief_type'],
    type,
  ];
  @override
  Future<void> clear() async {
    final layers = await controller.getLayerIds();
    for (final id in layerIds.reversed) {
      if (layers.contains(id)) await controller.removeLayer(id);
    }
    if ((await controller.getSourceIds()).contains(sourceId)) {
      await controller.removeSource(sourceId);
    }
  }

  @override
  Future<void> source(Map<String, Object?> collection) =>
      controller.addGeoJsonSource(sourceId, collection);
  @override
  Future<void> fills(ReliefMapStyle style) => controller.addFillLayer(
    sourceId,
    layerIds[0],
    FillLayerProperties(
      fillColor: [
        'match',
        ['get', 'relief_type'],
        'deeper',
        style.deeper,
        style.shallower,
      ],
      fillOpacity: 0.14,
    ),
    filter: ['any', filter('deeper'), filter('shallower')],
    enableInteraction: false,
  );
  @override
  Future<void> halo(ReliefMapStyle style) => controller.addLineLayer(
    sourceId,
    layerIds[1],
    LineLayerProperties(lineColor: style.halo, lineWidth: 5, lineOpacity: 0.9),
    enableInteraction: false,
  );
  @override
  Future<void> boundaries(ReliefMapStyle style) async {
    await controller.addLineLayer(
      sourceId,
      layerIds[2],
      LineLayerProperties(lineColor: style.boundary, lineWidth: 1.8),
      filter: ['any', filter('boundary'), filter('profile-break')],
      enableInteraction: false,
    );
    await controller.addCircleLayer(
      sourceId,
      layerIds[5],
      CircleLayerProperties(
        circleColor: style.boundary,
        circleRadius: 3,
        circleStrokeColor: style.halo,
        circleStrokeWidth: 1,
      ),
      filter: filter('profile-break'),
      enableInteraction: false,
    );
  }

  @override
  Future<void> deeper(ReliefMapStyle style) => controller.addLineLayer(
    sourceId,
    layerIds[3],
    LineLayerProperties(
      lineColor: style.deeper,
      lineWidth: 2.5,
      lineDasharray: [3, 2],
    ),
    filter: ['any', filter('deeper'), filter('profile-channel')],
    enableInteraction: false,
  );
  @override
  Future<void> shallower(ReliefMapStyle style) => controller.addLineLayer(
    sourceId,
    layerIds[4],
    LineLayerProperties(
      lineColor: style.shallower,
      lineWidth: 2.5,
      lineDasharray: [1, 2],
    ),
    filter: filter('shallower'),
    enableInteraction: false,
  );
}
