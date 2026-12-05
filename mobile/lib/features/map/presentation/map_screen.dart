import 'dart:async';
import 'dart:math' as math;

import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/favorites/domain/favorite_waterbody.dart';
import 'package:fishtactix/features/favorites/presentation/favorites_sheet.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/map/data/depth_grid_repository.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/depth_area.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/offline_area.dart';
import 'package:fishtactix/features/map/presentation/depth_grid_poller.dart';
import 'package:fishtactix/features/map/presentation/map_actions.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/map/presentation/offline_areas_sheet.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/features/map/presentation/waterbody_details_screen.dart';
import 'package:fishtactix/features/map/presentation/waterbody_selection_distance.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_control.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_layer.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

/// Map (§6, roadmap 2.4.2): the base map from the provider registry and,
/// for a tapped waterbody, its depth mode and measured depth zones.
class MapScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

sealed class _Selection {
  const new();
}

class _Nothing extends _Selection {
  const new();
}

class _Loading extends _Selection {
  const new();
}

class _Missing extends _Selection {
  const new();
}

class _Offline extends _Selection {
  const new();
}

class _Found extends _Selection {
  const new(this.facts, {required this.selectedPoint, this.offline = false});

  final RiverSection selectedPoint;

  final WaterbodyFacts facts;

  /// Saved facts shown because the network failed.
  final bool offline;
}

class _MapScreenState extends ConsumerState<MapScreen> {
  static const _source = 'depth-zones';
  static const _fill = 'depth-zones-fill';
  static const _line = 'depth-zones-line';
  static const _gridSource = 'depth-grid';
  static const _gridFill = 'depth-grid-fill';

  /// Lighter is shallower; by the lower bound of each measured class.
  static const List<Object> _depthColor = [
    'interpolate',
    ['linear'],
    ['get', 'depth_min_m'],
    0,
    '#cfe8f3',
    3,
    '#8cc4e0',
    10,
    '#3d8fc4',
    20,
    '#1f5f99',
    40,
    '#0b3460',
  ];

  Basemap? _basemap;
  MapLibreMapController? _controller;
  bool _styleLoaded = false;
  ReliefMapLayer? _reliefLayer;
  int _reliefStyleEpoch = 0;
  Circle? _sectionMarker;
  int _markerGeneration = 0;
  _Selection _selection = const _Nothing();
  int _request = 0;
  int _cameraRequest = 0;

  /// Only in-flight keys stay in memory; route answers are read from local DB.
  final Set<String> _travelInFlight = {};
  final Set<String> _travelCompleted = {};

  bool _locating = false;

  /// Waterbody whose depth grid is on the map; guards late network answers.
  DepthArea? _gridArea;
  int _gridEpoch = 0;
  Future<void> _gridRender = Future.value();
  String? _gridCredit;
  bool _gridModelled = false;
  ReliefMapView? _gridRelief;
  bool _showingGridRelief = false;

  ReliefMapView? _profileFor(String body) =>
      _gridRelief?.body == body ? _gridRelief : null;

  /// The selected waterbody's grid is being computed on the server.
  bool _gridPending = false;

  /// Re-checks a pending grid while its waterbody stays selected.
  late final DepthGridPoller _gridPoller = DepthGridPoller(
    check: (selection) async {
      final area = _gridArea;
      if (area == null || selection != '$_gridEpoch') return null;
      return await ref.read(depthGridRepositoryProvider).refreshArea(area);
    },
    onGrid: (selection, grid) {
      if (!mounted || selection != '$_gridEpoch') return;
      setState(() => _gridPending = grid.isPending);
      unawaited(_showGrid(grid, _gridEpoch));
    },
  );

  /// Shows the position dot only with the user's permission.
  bool _locationGranted = false;

  MapRepository get _repo => ref.read(mapRepositoryProvider);

  /// A waterbody opened from the home screen before the map was created.
  LatLng? _pendingFocus;

  /// The waterbody the camera was last fitted to; refreshes do not move it.
  String? _framedId;
  RiverSection? _framedSection;

  @override
  void dispose() {
    _gridPoller.stop();
    _reliefLayer?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadBasemap());
    unawaited(_checkLocation());
    // Home asks to open a waterbody; the tab stays alive between visits.
    ref.listenManual(mapFocusProvider, (_, next) {
      if (next != null) {
        unawaited(Future.microtask(_applyFocus));
      }
    }, fireImmediately: true);
  }

  Future<void> _applyFocus() async {
    final target = ref.read(mapFocusProvider.notifier).take();
    if (target == null || !mounted) {
      return;
    }
    final at = LatLng(target.latitude, target.longitude);
    final controller = _controller;
    if (controller == null) {
      _pendingFocus = at;
    } else {
      await controller.animateCamera(CameraUpdate.newLatLngZoom(at, 11));
    }
    await _select(at, selectedWaterbody: target.waterbody);
  }

  Future<void> _checkLocation() async {
    final access = await ref.read(locationServiceProvider).access();
    if (mounted) {
      setState(() => _locationGranted = access == LocationAccess.granted);
    }
  }

  Future<void> _loadBasemap() async {
    final saved = await _repo.savedBasemap();
    if (!mounted) {
      return;
    }
    setState(() => _basemap = saved);
    try {
      final fresh = await _repo.refreshBasemap();
      if (mounted) {
        // Limits and attribution may change without the style; only a new
        // style reloads the map.
        setState(() {
          _styleLoaded = _styleLoaded && fresh.styleUrl == saved.styleUrl;
          _basemap = fresh;
        });
      }
    } on AppFailure {
      // Offline: keep the saved or built-in base map.
    }
  }

  /// The local database answers first (§24); the network only refreshes
  /// facts that are missing or older than [WaterbodyFacts.refreshAfter].
  Future<void> _select(LatLng at, {WaterbodySummary? selectedWaterbody}) async {
    final request = ++_request;
    final selectedPoint = (latitude: at.latitude, longitude: at.longitude);
    final owner = ref.read(fishingOwnerProvider);
    final access = ref.read(mediaOwnerContextProvider);
    final session = owner == null
        ? null
        : await ref
              .read(fishingSessionRepositoryProvider)
              .watchActive(owner)
              .first
              .onError((_, _) => null);
    bool currentSelection() =>
        mounted &&
        request == _request &&
        ref.read(fishingOwnerProvider) == owner &&
        ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
        ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
    if (!currentSelection()) return;
    Future<void> rememberForecast(WaterbodyFacts facts) async {
      if (owner == null || session == null || !currentSelection()) return;
      await ref
          .read(fishingSpeciesSuggestionsRepositoryProvider)
          .selectForecastContext(
            owner,
            session.id,
            FishingStartInput(
              waterbodyId: facts.summary.id,
              placeName: facts.summary.name,
              point: GridPoint.rounded(at.latitude, at.longitude),
              section: facts.section == null
                  ? null
                  : GridPoint.rounded(
                      facts.section!.latitude,
                      facts.section!.longitude,
                    ),
            ),
            selectionIsCurrent: currentSelection,
          );
    }

    final nearbyCache = await _repo.savedAt(at.latitude, at.longitude);
    final cached =
        selectedWaterbody != null &&
            nearbyCache?.summary.id != selectedWaterbody.id
        ? null
        : nearbyCache;
    final saved = cached == null
        ? null
        : await _repo.atSection(cached, at.latitude, at.longitude);
    if (!currentSelection()) return;
    await _show(
      saved == null
          ? const _Loading()
          : _Found(saved, selectedPoint: selectedPoint),
      frame: saved?.section != null,
    );
    if (saved != null) await rememberForecast(saved);
    if (!currentSelection()) return;
    _Selection next;
    try {
      // A precise river may have been added over an older lake outline.
      final candidate =
          selectedWaterbody ??
          await _repo.waterbodyAt(at.latitude, at.longitude);
      if (saved != null &&
          candidate?.id == saved.summary.id &&
          !saved.isStale(DateTime.now())) {
        next = _Found(saved, selectedPoint: selectedPoint);
      } else {
        final fresh = candidate == null
            ? null
            : await _repo.fetchAt(
                at.latitude,
                at.longitude,
                candidate: candidate,
              );
        next = fresh == null
            ? const _Missing()
            : _Found(
                await _repo.atSection(fresh, at.latitude, at.longitude),
                selectedPoint: selectedPoint,
              );
      }
    } on NetworkFailure {
      next = saved == null
          ? const _Offline()
          : _Found(saved, selectedPoint: selectedPoint, offline: true);
    } on AppFailure {
      next = saved == null
          ? const _Missing()
          : _Found(saved, selectedPoint: selectedPoint);
    }
    if (currentSelection()) {
      await _show(next);
      if (next case _Found(:final facts)) await rememberForecast(facts);
      if (!currentSelection()) return;
      if (next case _Found(:final facts, offline: false)) {
        unawaited(_loadTravel(facts));
        await _refreshWeather(facts, request);
      }
    }
  }

  /// Asked only on the user's tap of a waterbody that is not right here; a
  /// paid provider answers (ADR-0017).
  Future<void> _loadTravel(WaterbodyFacts facts) async {
    final point = ref.read(weatherFactsProvider).value?.point;
    final outline = facts.outline;
    final id = facts.summary.id;
    final owner = ref.read(favoritesOwnerProvider);
    final key =
        '$owner/${facts.travelKey}/${point?.latitude}/${point?.longitude}';
    final distance = _distanceToSelection(facts, point);
    if (owner == null ||
        point == null ||
        outline == null ||
        _travelInFlight.contains(key) ||
        _travelCompleted.contains(key) ||
        (distance != null && distance < WaterbodyCard.nearM)) {
      return;
    }
    _travelInFlight.add(key);
    try {
      await _repo.travel(id, point, section: facts.section, ownerId: owner);
      _travelCompleted.add(key);
    } on AppFailure {
      // An error leaves an unknown route, not a claim that no road exists.
    } finally {
      _travelInFlight.remove(key);
    }
  }

  /// Weather is secondary: without it the card still shows the rest.
  Future<void> _refreshWeather(WaterbodyFacts facts, int request) async {
    if (!facts.weatherIsStale(DateTime.now())) {
      return;
    }
    try {
      final updated = await _repo.refreshWeather(facts);
      if (mounted && request == _request) {
        final current = _selection;
        if (current is _Found) {
          setState(
            () => _selection = _Found(
              updated,
              selectedPoint: current.selectedPoint,
            ),
          );
        }
      }
    } on AppFailure {
      // Keep the saved weather, if any, with its time.
    }
  }

  Future<void> _show(_Selection selection, {bool frame = true}) async {
    final oldBody = _selection is _Found
        ? (_selection as _Found).facts.summary.id
        : null;
    setState(() => _selection = selection);
    final newBody = selection is _Found ? selection.facts.summary.id : null;
    if (oldBody != newBody ||
        selection is! _Found ||
        selection.facts.depths.reliefSources.isEmpty) {
      unawaited(_renderRelief(null).catchError((Object error) {}));
    }
    await _showZones(selection is _Found ? selection.facts.depths : null);
    if (mounted) {
      _reliefLayer?.invalidate();
      setState(() => _reliefStyleEpoch++);
    }
    unawaited(_loadGrid(selection is _Found ? selection : null));
    await _markSection(selection is _Found ? selection.facts : null);
    if (selection case _Found(:final facts)
        when frame &&
            (facts.section != _framedSection ||
                facts.summary.id != _framedId)) {
      await _frame(facts);
    }
  }

  /// Fits the waterbody into the part of the map above the card, so its
  /// depth zones are seen (found on the emulator: the card hid the lake).
  Future<void> _frame(WaterbodyFacts facts) async {
    final controller = _controller;
    final outline = facts.outline;
    final section = facts.section;
    final details = facts.details;
    if (controller == null ||
        !mounted ||
        (outline == null && section == null && details == null)) {
      return;
    }
    final cameraRequest = ++_cameraRequest;
    if (_locating) setState(() => _locating = false);
    _framedId = facts.summary.id;
    _framedSection = facts.section;
    if (section != null || outline == null) {
      final request = _request;
      final zoom = math.max<double>(controller.cameraPosition?.zoom ?? 13, 13);
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(
            section?.latitude ?? details!.centroidLatitude,
            section?.longitude ?? details!.centroidLongitude,
          ),
          zoom,
        ),
      );
      if (!mounted || request != _request || cameraRequest != _cameraRequest) {
        return;
      }
      await controller.animateCamera(
        CameraUpdate.scrollBy(0, MediaQuery.sizeOf(context).height * 0.25),
      );
      return;
    }
    final b = outline.bounds;
    final size = MediaQuery.sizeOf(context);
    // The card takes at most half of the screen (see the panel below).
    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(b.minLatitude, b.minLongitude),
          northeast: LatLng(b.maxLatitude, b.maxLongitude),
        ),
        left: 32,
        top: 96,
        right: 32,
        bottom: size.height * 0.5 + 24,
      ),
    );
  }

  Future<void> _markSection(WaterbodyFacts? facts) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded || !mounted) return;
    final request = _request;
    final generation = ++_markerGeneration;
    final selected = facts?.section;
    final old = _sectionMarker;
    _sectionMarker = null;
    if (old != null) {
      await controller.removeCircle(old);
    }
    if (selected == null ||
        !mounted ||
        request != _request ||
        generation != _markerGeneration) {
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    String hex(Color color) =>
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    final marker = await controller.addCircle(
      CircleOptions(
        geometry: LatLng(selected.latitude, selected.longitude),
        circleRadius: 6,
        circleColor: hex(scheme.primary),
        circleStrokeWidth: 2,
        circleStrokeColor: hex(scheme.onPrimary),
      ),
    );
    if (!mounted || request != _request || generation != _markerGeneration) {
      await controller.removeCircle(marker);
      return;
    }
    _sectionMarker = marker;
  }

  double? _distanceToSelection(WaterbodyFacts facts, GridPoint? user) =>
      waterbodySelectionDistance(facts, user);

  Future<void> _clear() async {
    final request = ++_request;
    _framedId = null;
    _framedSection = null;
    setState(() => _selection = const _Nothing());
    await _renderRelief(null).catchError((Object error) {});
    await _showZones(null);
    unawaited(_loadGrid(null));
    if (request == _request) await _markSection(null);
  }

  Future<void> _renderRelief(ReliefMapView? view) async {
    if (!mounted || !_styleLoaded) return;
    if (view != null) {
      final selection = _selection;
      if (selection is! _Found ||
          selection.facts.summary.id != view.body ||
          (view.profile
              ? _profileFor(view.body)?.key != view.key
              : !selection.facts.depths.reliefSources.containsKey(
                  view.dataset,
                ))) {
        return;
      }
    }
    _showingGridRelief = view?.profile == true;
    await _reliefLayer?.update(
      view,
      ReliefMapStyle.fromTheme(Theme.of(context)),
    );
  }

  Future<void> _restoreMapStyle() async {
    _styleLoaded = true;
    _reliefLayer?.invalidate();
    await _renderRelief(null).catchError((Object error) {});
    final selection = _selection;
    await _showZones(selection is _Found ? selection.facts.depths : null);
    if (!mounted) return;
    setState(() => _reliefStyleEpoch++);
    unawaited(_markSection(selection is _Found ? selection.facts : null));
    unawaited(_loadGrid(selection is _Found ? selection : null));
  }

  Future<void> _showZones(WaterbodyDepths? depths) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) {
      return;
    }
    final ids = await controller.getLayerIds();
    if (ids.contains(_fill)) {
      await controller.removeLayer(_fill);
      await controller.removeLayer(_line);
      await controller.removeSource(_source);
    }
    if (depths == null || !depths.hasZones) {
      return;
    }
    await controller.addGeoJsonSource(_source, depths.zones);
    await controller.addFillLayer(
      _source,
      _fill,
      const FillLayerProperties(fillColor: _depthColor, fillOpacity: 0.6),
    );
    await controller.addLineLayer(
      _source,
      _line,
      const LineLayerProperties(lineColor: '#0b3460', lineWidth: 0.6),
    );
  }

  /// Shows the fused nearshore depth grid (ADR-0062): the saved one at once,
  /// then a fresh copy when the network allows. Sources are not shown.
  ///
  /// A grid not computed yet is requested by the repository; while it is
  /// pending the card says so and the map asks again every minute.
  Future<void> _loadGrid(_Found? selection) async {
    final epoch = ++_gridEpoch;
    _gridPoller.stop();
    final area = selection == null
        ? null
        : DepthArea.around(
            selection.facts.summary.id,
            selection.selectedPoint.latitude,
            selection.selectedPoint.longitude,
          );
    _gridArea = area;
    if (_gridPending && mounted) setState(() => _gridPending = false);
    await _showGrid(null, epoch);
    if (area == null || !mounted || epoch != _gridEpoch) return;
    final repo = ref.read(depthGridRepositoryProvider);
    final saved = await repo.savedArea(area);
    if (!mounted || epoch != _gridEpoch) return;
    await _showGrid(saved, epoch);
    try {
      final fresh = await repo.refreshArea(area);
      if (!mounted || epoch != _gridEpoch) return;
      final pending = fresh?.isPending ?? false;
      setState(() => _gridPending = pending);
      await _showGrid(fresh, epoch);
      if (pending && mounted && epoch == _gridEpoch) {
        _gridPoller.watch('$epoch');
      }
    } on AppFailure {
      // Offline: keep the saved area and retry while it stays selected.
      if (mounted && epoch == _gridEpoch) _gridPoller.watch('$epoch');
    }
  }

  Future<void> _showGrid(DepthGrid? grid, int epoch) {
    final rendering = _gridRender.then((_) => _renderGrid(grid, epoch));
    _gridRender = rendering.onError<Object>((_, _) {});
    return rendering;
  }

  Future<void> _renderGrid(DepthGrid? grid, int epoch) async {
    if (epoch != _gridEpoch || !mounted) return;
    if (_gridRelief?.key != grid?.profileRelief?.key ||
        _gridCredit != grid?.attribution ||
        _gridModelled != (grid?.hasModelFallback ?? false)) {
      setState(() {
        _gridRelief = grid?.profileRelief;
        _gridCredit = grid?.attribution;
        _gridModelled = grid?.hasModelFallback ?? false;
      });
      if (_showingGridRelief) {
        await _renderRelief(_gridRelief);
      }
    }
    final controller = _controller;
    if (controller == null || !_styleLoaded || !mounted) {
      return;
    }
    final ids = await controller.getLayerIds();
    if (ids.contains(_gridFill)) {
      await controller.removeLayer(_gridFill);
      await controller.removeSource(_gridSource);
    }
    if (grid == null || !grid.hasCells) {
      return;
    }
    await controller.addGeoJsonSource(_gridSource, grid.toGeoJson());
    // Below measured zone outlines, so a measured map stays readable on top.
    await controller.addFillLayer(
      _gridSource,
      _gridFill,
      const FillLayerProperties(fillColor: _depthColor, fillOpacity: 0.55),
      belowLayerId: ids.contains(_fill) ? _fill : null,
    );
  }

  /// Moves the map to the user's approximate position, asking for the
  /// permission (or opening the settings) first when needed.
  Future<void> _goToMyLocation() async {
    final cameraRequest = ++_cameraRequest;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final location = ref.read(locationServiceProvider);
    var access = await location.access();
    if (access != LocationAccess.granted) {
      await ref.read(weatherControllerProvider.notifier).allow();
      access = await location.access();
    }
    if (!mounted || cameraRequest != _cameraRequest) {
      return;
    }
    setState(() => _locationGranted = access == LocationAccess.granted);
    if (access != LocationAccess.granted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (access) {
            LocationAccess.serviceDisabled => l10n.weatherServiceDisabled,
            LocationAccess.deniedForever => l10n.weatherDeniedForever,
            _ => l10n.mapLocationNeeded,
          }),
        ),
      );
      return;
    }
    setState(() => _locating = true);
    final fresh = await location.current();
    if (!mounted || cameraRequest != _cameraRequest) {
      return;
    }
    setState(() => _locating = false);
    // The last approximate position saved with the weather is better than
    // nothing (e.g. indoors without Wi-Fi positioning).
    final point = fresh ?? ref.read(weatherFactsProvider).value?.point;
    if (point == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.weatherPositionUnavailable)),
      );
      return;
    }
    if (fresh == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.mapLastKnownLocation)),
      );
    }
    await _controller?.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(point.latitude, point.longitude), 12),
    );
  }

  Future<void> _openFavorites(String ownerId) async {
    final picked = await showModalBottomSheet<FavoriteWaterbody>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FavoritesSheet(ownerId: ownerId),
    );
    final lat = picked?.latitude;
    final lon = picked?.longitude;
    if (!mounted || lat == null || lon == null) {
      return;
    }
    final at = LatLng(lat, lon);
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(at, 11));
    await _select(at);
  }

  Future<void> _toggleFavorite(
    String ownerId,
    WaterbodyFacts facts,
    bool favorite,
  ) {
    final details = facts.details;
    final bounds = facts.outline?.bounds;
    return ref
        .read(favoritesRepositoryProvider)
        .setFavorite(
          ownerId,
          waterbodyId: facts.summary.id,
          favorite: !favorite,
          name: facts.summary.name,
          latitude:
              facts.section?.latitude ??
              details?.centroidLatitude ??
              (bounds == null
                  ? null
                  : (bounds.minLatitude + bounds.maxLatitude) / 2),
          longitude:
              facts.section?.longitude ??
              details?.centroidLongitude ??
              (bounds == null
                  ? null
                  : (bounds.minLongitude + bounds.maxLongitude) / 2),
        );
  }

  Future<void> _openOfflineAreas(Basemap basemap) async {
    final controller = _controller;
    if (controller == null) {
      return;
    }
    final region = await controller.getVisibleRegion();
    final zoom = controller.cameraPosition?.zoom ?? 0;
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => OfflineAreasSheet(
        basemap: basemap,
        visible: GeoBounds(
          south: region.southwest.latitude,
          west: region.southwest.longitude,
          north: region.northeast.latitude,
          east: region.northeast.longitude,
        ),
        zoom: zoom,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final basemap = _basemap;
    final point = ref.watch(weatherFactsProvider).value?.point;
    final units = ref.watch(displayUnitsProvider).value ?? const DisplayUnits();
    final format = MeasurementFormatter(units: units, l10n: l10n);
    final owner = ref.watch(favoritesOwnerProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.mapTitle),
        actions: [
          if (owner != null)
            IconButton(
              tooltip: l10n.favoritesTitle,
              icon: const Icon(Icons.star_outline),
              onPressed: () => unawaited(_openFavorites(owner)),
            ),
          if (basemap != null)
            IconButton(
              tooltip: l10n.offlineMapsTitle,
              icon: const Icon(Icons.download_for_offline_outlined),
              onPressed: () => unawaited(_openOfflineAreas(basemap)),
            ),
        ],
      ),
      bottomNavigationBar: basemap == null
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                basemap.attribution,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
      body: basemap == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                MapLibreMap(
                  key: ValueKey(basemap.styleUrl),
                  styleString: basemap.styleUrl,
                  initialCameraPosition: switch ((_pendingFocus, point)) {
                    (final focus?, _) => CameraPosition(
                      target: focus,
                      zoom: 11,
                    ),
                    (null, final p?) => CameraPosition(
                      target: LatLng(p.latitude, p.longitude),
                      zoom: 10,
                    ),
                    _ => const CameraPosition(
                      target: LatLng(55, 25),
                      zoom: 3.5,
                    ),
                  },
                  onMapCreated: (controller) {
                    _styleLoaded = false;
                    _reliefLayer?.dispose();
                    _controller = controller;
                    _reliefLayer = ReliefMapLayer(
                      MapLibreReliefSurface(controller),
                    );
                    final focus = _pendingFocus;
                    _pendingFocus = null;
                    // A waterbody found before the map existed is fitted now.
                    if (_selection case _Found(:final facts)) {
                      unawaited(_frame(facts));
                    } else if (focus != null) {
                      unawaited(
                        controller.animateCamera(
                          CameraUpdate.newLatLngZoom(focus, 11),
                        ),
                      );
                    }
                  },
                  // The current zoom decides what an offline area includes.
                  trackCameraPosition: true,
                  onStyleLoadedCallback: () => unawaited(_restoreMapStyle()),
                  onMapClick: (_, at) => unawaited(_select(at)),
                  attributionEnabled: false,
                  // The dot comes from the phone; nothing leaves the device.
                  myLocationEnabled: _locationGranted,
                  rotateGesturesEnabled: false,
                  tiltGesturesEnabled: false,
                ),
                if (_selection case _Found(:final facts)
                    when facts.depths.reliefSources.isNotEmpty ||
                        _profileFor(facts.summary.id) != null)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (MediaQuery.sizeOf(context).width - 96).clamp(
                          0,
                          240,
                        ),
                        maxHeight: MediaQuery.sizeOf(context).height * 0.35,
                      ),
                      child: SingleChildScrollView(
                        child: ReliefMapControl(
                          key: ValueKey('relief/${facts.summary.id}'),
                          body: facts.summary.id,
                          sources: {
                            ...facts.depths.reliefSources,
                            if (_profileFor(facts.summary.id) != null)
                              ReliefMapView.profileDataset: l10n.depthEstimate,
                          },
                          profile: _profileFor(facts.summary.id),
                          styleEpoch: _reliefStyleEpoch,
                          onChanged: _renderRelief,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 16,
                  right: 16,
                  child: MapActions(
                    locating: _locating,
                    onMyLocation: () => unawaited(_goToMyLocation()),
                    onReturnToSelection: switch (_selection) {
                      _Found(:final facts)
                          when facts.outline != null ||
                              facts.section != null ||
                              facts.details != null =>
                        () => unawaited(_frame(facts)),
                      _ => null,
                    },
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    // The map stays visible above a long card.
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.5,
                      ),
                      child: SingleChildScrollView(
                        child: _panel(context, format, point),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _panel(
    BuildContext context,
    MeasurementFormatter format,
    GridPoint? userPoint,
  ) {
    final l10n = AppLocalizations.of(context);
    return switch (_selection) {
      _Nothing() => _Hint(text: l10n.mapTapHint, icon: Icons.touch_app),
      _Loading() => const Padding(
        padding: EdgeInsets.all(24),
        child: CircularProgressIndicator(),
      ),
      _Missing() => _Hint(text: l10n.mapNoWaterbody, icon: Icons.water),
      _Offline() => _Hint(text: l10n.mapOffline, icon: Icons.cloud_off),
      _Found(:final facts, :final offline, :final selectedPoint) => _card(
        facts,
        offline: offline,
        selectedPoint: selectedPoint,
        format: format,
        userPoint: userPoint,
      ),
    };
  }

  Widget _card(
    WaterbodyFacts facts, {
    required bool offline,
    required RiverSection selectedPoint,
    required MeasurementFormatter format,
    required GridPoint? userPoint,
  }) {
    final owner = ref.watch(favoritesOwnerProvider);
    final favorite = owner == null
        ? null
        : ref.watch(isFavoriteProvider((owner, facts.summary.id))).value;
    final stored = ref.watch(
      waterbodyFactsProvider((id: facts.summary.id, section: facts.section)),
    );
    final local = stored.value;
    if (local == null) {
      return stored.isLoading
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            )
          : const SizedBox.shrink();
    }
    final route = owner == null || userPoint == null
        ? null
        : ref
              .watch(
                savedTravelProvider((
                  ownerId: owner,
                  id: facts.summary.id,
                  from: userPoint,
                  section: facts.section,
                )),
              )
              .value;
    return WaterbodyCard(
      summary: local.summary,
      depths: local.depths,
      format: format,
      savedAt: offline ? local.fetchedAt : null,
      details: local.details,
      distanceM: _distanceToSelection(local, userPoint),
      section: local.section,
      selectedPoint: selectedPoint,
      weather: local.weather,
      travel: route?.estimate,
      weatherSavedAt: local.weatherFetchedAt,
      travelSavedAt: route?.fetchedAt,
      onOpenDetails: () {
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => WaterbodyDetailsScreen(
              waterbodyId: local.summary.id,
              section: local.section,
              selectedPoint: selectedPoint,
              offline: offline,
            ),
          ),
        );
      },
      depthGridPending:
          _gridPending && _gridArea?.waterbodyId == local.summary.id,
      depthGridAttribution: _gridArea?.waterbodyId == local.summary.id
          ? _gridCredit
          : null,
      depthGridEstimated:
          _gridArea?.waterbodyId == local.summary.id && _gridModelled,
      favorite: favorite,
      onToggleFavorite: owner == null || favorite == null
          ? null
          : () => unawaited(_toggleFavorite(owner, local, favorite)),
      onClose: () => unawaited(_clear()),
    );
  }
}

class _Hint extends StatelessWidget {
  const new({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.all(12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Flexible(child: Text(text)),
        ],
      ),
    ),
  );
}
