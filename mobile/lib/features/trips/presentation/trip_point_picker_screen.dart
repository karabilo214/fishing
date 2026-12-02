import 'dart:async';

import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses a point without claiming its address or time zone.
/// Road access and legality remain unknown.
class TripPointPickerScreen extends ConsumerStatefulWidget {
  const new({required this.title, this.initialPoint, super.key});
  final String title;
  final TripGeoPoint? initialPoint;

  @override
  ConsumerState<TripPointPickerScreen> createState() => _TripPointPickerState();
}

class _TripPointPickerState extends ConsumerState<TripPointPickerScreen> {
  Basemap? _basemap;
  MapLibreMapController? _controller;
  LatLng? _selected;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPoint;
    if (initial != null) {
      _selected = LatLng(initial.latitude, initial.longitude);
    }
    unawaited(_loadLocalBasemap());
  }

  Future<void> _loadLocalBasemap() async {
    final saved = await ref.read(mapRepositoryProvider).savedBasemap();
    if (mounted) setState(() => _basemap = saved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final basemap = _basemap;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: basemap == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l10n.tripMapInstructions),
                ),
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      MapLibreMap(
                        styleString: basemap.styleUrl,
                        initialCameraPosition: CameraPosition(
                          target: _selected ?? const LatLng(55, 25),
                          zoom: _selected == null ? 3.5 : 10,
                        ),
                        trackCameraPosition: true,
                        onMapCreated: (controller) => _controller = controller,
                        onCameraIdle: () {
                          final point = _controller?.cameraPosition?.target;
                          if (point != null && mounted) {
                            setState(() => _selected = point);
                          }
                        },
                        onMapClick: (_, point) {
                          setState(() => _selected = point);
                          unawaited(
                            _controller?.animateCamera(
                              CameraUpdate.newLatLng(point),
                            ),
                          );
                        },
                        attributionEnabled: false,
                        rotateGesturesEnabled: false,
                        tiltGesturesEnabled: false,
                      ),
                      const IgnorePointer(child: Icon(Icons.add, size: 40)),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(l10n.tripTimezoneUnknown),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: _selected == null
                              ? null
                              : () {
                                  final point = _selected!;
                                  Navigator.of(context).pop(
                                    TripPlace(
                                      point: TripGeoPoint(
                                        point.latitude,
                                        point.longitude,
                                      ),
                                      label: l10n.tripMapPointSelected,
                                    ),
                                  );
                                },
                          child: Text(l10n.confirmButton),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          basemap.attribution,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
