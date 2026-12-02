import 'dart:async';
import 'dart:math' as math;

import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

class TripRouteMapData {
  const new({this.origin, this.destination, this.geometry});
  final TripGeoPoint? origin;
  final TripGeoPoint? destination;
  final TripRouteGeometry? geometry;
}

typedef TripRouteMapBuilder = Widget Function(BuildContext, TripRouteMapData);

/// The route is provider geometry only. Markers remain the user's exact points.
class TripRouteMap extends ConsumerStatefulWidget {
  const new({required this.data, super.key});
  final TripRouteMapData data;
  @override
  ConsumerState<TripRouteMap> createState() => _TripRouteMapState();
}

class _TripRouteMapState extends ConsumerState<TripRouteMap> {
  Basemap? _basemap;
  bool _failed = false;
  bool _drawing = false;
  MapLibreMapController? _controller;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final saved = await ref.read(mapRepositoryProvider).savedBasemap();
      if (mounted) setState(() => _basemap = saved);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _draw() async {
    final controller = _controller;
    if (controller == null || !mounted || _drawing) {
      return;
    }
    _drawing = true;
    try {
      final sources = await controller.getSourceIds();
      if (!mounted || sources.contains('trip-points')) {
        return;
      }
      final scheme = Theme.of(context).colorScheme;
      String color(Color value) =>
          '#${value.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
      final geometry = widget.data.geometry;
      if (geometry != null) {
        await controller.addGeoJsonSource('trip-road', {
          'type': 'Feature',
          'geometry': geometry.toJson(),
          'properties': <String, Object?>{},
        });
        if (!mounted) return;
        await controller.addLineLayer(
          'trip-road',
          'trip-road-line',
          LineLayerProperties(lineColor: color(scheme.primary), lineWidth: 5),
        );
      }
      final points = <({String label, TripGeoPoint point})>[
        if (widget.data.origin case final TripGeoPoint point)
          (label: 'A', point: point),
        if (widget.data.destination case final TripGeoPoint point)
          (label: 'B', point: point),
      ];
      if (!mounted) return;
      await controller.addGeoJsonSource('trip-points', {
        'type': 'FeatureCollection',
        'features': [
          for (final item in points)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [item.point.longitude, item.point.latitude],
              },
              'properties': {'label': item.label},
            },
        ],
      });
      if (!mounted) return;
      await controller.addCircleLayer(
        'trip-points',
        'trip-point-circles',
        CircleLayerProperties(
          circleRadius: 12,
          circleColor: color(scheme.surface),
          circleStrokeColor: color(scheme.primary),
          circleStrokeWidth: 3,
        ),
      );
      if (!mounted) return;
      await controller.addSymbolLayer(
        'trip-points',
        'trip-point-labels',
        SymbolLayerProperties(
          textField: ['get', 'label'],
          textSize: 14,
          textColor: color(scheme.onSurface),
          textAllowOverlap: true,
        ),
      );
      final all = [
        for (final item in points) item.point,
        if (geometry != null)
          for (final line in geometry.lines) ...line,
      ];
      if (all.isEmpty || !mounted) return;
      final minLat = all.map((p) => p.latitude).reduce(math.min);
      final maxLat = all.map((p) => p.latitude).reduce(math.max);
      final minLon = all.map((p) => p.longitude).reduce(math.min);
      final maxLon = all.map((p) => p.longitude).reduce(math.max);
      if (minLat == maxLat && minLon == maxLon) {
        await controller.moveCamera(
          CameraUpdate.newLatLngZoom(LatLng(minLat, minLon), 12),
        );
      } else {
        await controller.moveCamera(
          CameraUpdate.newLatLngBounds(
            LatLngBounds(
              southwest: LatLng(minLat, minLon),
              northeast: LatLng(maxLat, maxLon),
            ),
            left: 32,
            right: 32,
            top: 32,
            bottom: 32,
          ),
        );
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      _drawing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final basemap = _basemap;
    if (_failed) return Center(child: Text(l.tripRouteMapUnavailable));
    if (basemap == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final initial = widget.data.origin ?? widget.data.destination;
    return Column(
      children: [
        Expanded(
          child: MapLibreMap(
            styleString: basemap.styleUrl,
            initialCameraPosition: CameraPosition(
              target: initial == null
                  ? const LatLng(0, 0)
                  : LatLng(initial.latitude, initial.longitude),
              zoom: 3.5,
            ),
            onMapCreated: (controller) => _controller = controller,
            onStyleLoadedCallback: () => unawaited(_draw()),
            attributionEnabled: false,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
          ),
        ),
        Text(basemap.attribution, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
