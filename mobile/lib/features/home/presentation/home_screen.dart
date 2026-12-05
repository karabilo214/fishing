import 'dart:async';

import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_session_entry.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/home/presentation/waterbody_silhouette.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/data/waterbody_rankings_repository.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/recommendations/domain/waterbody_ranking.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_calendar.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendations_section.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
import 'package:fishtactix/features/weather/presentation/weather_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Home (§6): where to go fishing. The offered waterbody on top with the
/// others in a carousel, each with its bite index; below, one weather strip
/// that opens the full weather. Reads only the local copy; updates it while
/// the screen is in use.
class HomeScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final AppLifecycleListener _lifecycle;

  WeatherController get _controller =>
      ref.read(weatherControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    unawaited(Future.microtask(_controller.start));
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_controller.resume()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  int _selectionRequest = 0;
  Future<void> _open(SuggestedWaterbody waterbody) async {
    final request = ++_selectionRequest;
    final access = ref.read(mediaOwnerContextProvider);
    bool current() =>
        mounted &&
        request == _selectionRequest &&
        ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
        ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
    final lat = waterbody.latitude;
    final lon = waterbody.longitude;
    if (access.ownerId != null) {
      final session = await ref
          .read(fishingSessionRepositoryProvider)
          .watchActive(access.ownerId!)
          .first;
      if (!current()) return;
      if (session != null) {
        await ref
            .read(fishingSpeciesSuggestionsRepositoryProvider)
            .selectForecastContext(
              access.ownerId!,
              session.id,
              FishingStartInput(
                waterbodyId: waterbody.id,
                placeName: waterbody.name,
                point: lat == null || lon == null
                    ? null
                    : GridPoint.rounded(lat, lon),
              ),
              selectionIsCurrent: current,
            );
      }
    }
    if (!current()) return;
    if (lat != null && lon != null) {
      ref.read(mapFocusProvider.notifier).request = MapFocus(
        lat,
        lon,
        waterbody: WaterbodySummary(
          id: waterbody.id,
          name: waterbody.name,
          names: waterbody.names,
          distanceM: waterbody.distanceM,
        ),
      );
    }
    if (mounted) context.go(AppRoutes.map);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final status = ref.watch(weatherControllerProvider);
    final facts = ref.watch(weatherFactsProvider).value;
    final suggestions = ref.watch(suggestionsProvider).value ?? const [];
    final localRanking = rankByActivity(suggestions, {
      for (final water in suggestions)
        water.id: ref
            .watch(
              waterbodyActivityProvider((
                id: water.id,
                latitude: water.latitude,
                longitude: water.longitude,
                meanDepthM: water.meanDepthM,
              )),
            )
            .asData
            ?.value,
    });
    final candidates = localRanking.items;
    final owner = ref.watch(recommendationOwnerProvider);
    final period = ref.watch(recommendationPeriodProvider);
    final calendar = ref.watch(recommendationCalendarProvider);
    final day = recommendationDays(period, calendar).first;
    WaterbodyRanking? comparison;
    if (owner != null && candidates.length >= 2 && candidates.length <= 64) {
      final timezone = ref.watch(recommendationTimezoneProvider).value;
      if (timezone != null) {
        final scope = WaterbodyRankingScope(
          userId: owner,
          waterbodyIds: candidates.map((w) => w.id),
          date: RecommendationScope.day(day),
          timezone: timezone,
          language: Localizations.localeOf(context).languageCode,
        );
        ref.watch(rankingRefreshProvider(scope));
        comparison = ref.watch(currentWaterbodyRankingProvider(scope));
      }
    }
    final ranked = (comparison?.order(candidates) ?? candidates)
        .take(10)
        .toList();
    final recommendFirst = comparison != null || localRanking.recommendFirst;
    final units = ref.watch(displayUnitsProvider).value ?? const DisplayUnits();
    final format = MeasurementFormatter(units: units, l10n: l10n);
    final access = status.access;
    final notice = status.positionUnavailable
        ? l10n.weatherPositionUnavailable
        : status.failure != null
        ? l10n.weatherUpdateFailed
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Image.asset(
            'assets/branding/fishtactix_logo_horizontal.png',
            height: 40,
            fit: BoxFit.contain,
            color: Theme.of(context).brightness == Brightness.dark
                ? Theme.of(context).colorScheme.onSurface
                : null,
            semanticLabel: l10n.appTitle,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _controller.refresh(force: true);
          ref.invalidate(rankingRefreshProvider);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 16),
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: FishingSessionEntry(allowStart: false),
            ),
            const SizedBox(height: 12),
            if (access != null && access != LocationAccess.granted) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LocationCard(access: access, onAllow: _controller.allow),
              ),
              const SizedBox(height: 16),
            ],
            if (notice != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: WeatherNotice(
                  icon: Icons.cloud_off_outlined,
                  text: notice,
                ),
              ),
              const SizedBox(height: 12),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: RecommendationsSection(waterbodies: candidates),
            ),
            const SizedBox(height: 16),
            if (ranked.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  l10n.homeWhereToFish,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (comparison != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l10n.recRankingOrder(
                      DateFormat.MMMEd(l10n.localeName).format(day),
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  height:
                      260 *
                      MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.6),
                  child: _WaterbodyCard(
                    key: ValueKey('offered-${ranked.first.id}'),
                    waterbody: ranked.first,
                    featured: true,
                    offered: recommendFirst,
                    format: format,
                    onTap: () => _open(ranked.first),
                  ),
                ),
              ),
              if (ranked.length > 1) ...[
                const SizedBox(height: 16),
                _Carousel(
                  items: ranked.skip(1).toList(),
                  format: format,
                  onOpen: _open,
                ),
              ],
            ] else if (comparison != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(l10n.recRankingNone),
              )
            else if (access == LocationAccess.granted)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: status.refreshing
                    ? const Center(child: CircularProgressIndicator())
                    : _NoWaterbodies(onMap: () => context.go(AppRoutes.map)),
              ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _WeatherStrip(
                facts: facts,
                format: format,
                onOpen: () => unawaited(context.push(AppRoutes.weather)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The offered waterbody first; the other options are a swipe away.
class _Carousel extends StatefulWidget {
  const new({required this.items, required this.format, required this.onOpen});

  final List<SuggestedWaterbody> items;
  final MeasurementFormatter format;
  final void Function(SuggestedWaterbody) onOpen;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final _pages = PageController(viewportFraction: 0.58);
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final items = widget.items;
    final scale = MediaQuery.textScalerOf(context).scale(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            l10n.homeOtherWaterbodies,
            style: theme.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          // Large text must not be cut off.
          height: 185 * scale.clamp(1, 1.6),
          child: PageView.builder(
            controller: _pages,
            padEnds: false,
            itemCount: items.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _WaterbodyCard(
                waterbody: items[i],
                offered: false,
                format: widget.format,
                onTap: () => widget.onOpen(items[i]),
              ),
            ),
          ),
        ),
        if (items.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < items.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _page
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _WaterbodyCard extends ConsumerWidget {
  const new({
    required this.waterbody,
    required this.offered,
    required this.format,
    required this.onTap,
    this.featured = false,
    super.key,
  });

  final SuggestedWaterbody waterbody;

  /// A recommendation supported by the ranking.
  final bool offered;
  final bool featured;
  final MeasurementFormatter format;
  final VoidCallback onTap;

  /// Text on the picture stays readable over any photo.
  static const _onPicture = Color(0xFFFFFFFF);

  static List<Shadow> _outline(Color color, {double width = 1}) => [
    for (final dx in [-1, 0, 1])
      for (final dy in [-1, 0, 1])
        if (dx != 0 || dy != 0)
          Shadow(color: color, offset: Offset(dx * width, dy * width)),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final image = waterbody.image;
    final bytes = image == null
        ? null
        : ref.watch(cachedImageProvider(image.url)).value;
    final foreground = bytes == null ? theme.colorScheme.onSurface : _onPicture;
    final outlineColor = bytes == null && theme.brightness == Brightness.light
        ? theme.colorScheme.surface
        : const Color(0xFF000000);
    final distance = waterbody.distanceM;
    final kind = switch (waterbody.kind) {
      'river' => l10n.waterbodyKindRiver,
      'lake' => l10n.waterbodyKindLake,
      'reservoir' => l10n.waterbodyKindReservoir,
      'regulated_lake' => l10n.waterbodyKindRegulatedLake,
      _ => null,
    };
    final area = waterbody.areaM2;
    final facts = [
      ?kind,
      if (area != null &&
          (waterbody.kind != 'river' || format.area(area) != format.area(0)))
        format.area(area),
      if (featured && distance != null && distance < 1000)
        l10n.waterbodyNearYou,
      if (featured && distance != null && distance >= 1000)
        l10n.waterbodyDistanceFromYou(
          format.distance(distance, fractionDigits: distance >= 10000 ? 0 : 1),
        ),
    ].join(' · ');
    final label = offered
        ? l10n.homeOffered
        : distance != null
        ? l10n.homeNearbyDistance(
            format.distance(
              distance,
              fractionDigits: distance >= 10000 ? 0 : 1,
            ),
          )
        : l10n.homeNearby;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: offered
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                excludeFromSemantics: true,
              )
            else
              WaterbodySilhouette(
                rings: waterbody.outline,
                axisOnly: waterbody.axisOnly,
              ),
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Align(
                alignment: Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: offered
                        ? theme.colorScheme.primary
                        : const Color(0x99000000),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          waterbody.favorite
                              ? Icons.star
                              : Icons.place_outlined,
                          size: 16,
                          color: offered
                              ? theme.colorScheme.onPrimary
                              : _onPicture,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: offered
                                  ? theme.colorScheme.onPrimary
                                  : _onPicture,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DefaultTextStyle.merge(
                style: TextStyle(shadows: _outline(outlineColor)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        waterbody.localizedName(l10n.localeName) != null
                            ? waterbody.localizedName(l10n.localeName)!
                            : switch (waterbody.kind) {
                                'river' => l10n.homeNearbyRiver,
                                'lake' ||
                                'regulated_lake' => l10n.homeNearbyLake,
                                _ => l10n.homeNearbyWaterbody,
                              },
                        style:
                            (featured
                                    ? theme.textTheme.headlineSmall
                                    : theme.textTheme.titleMedium)
                                ?.copyWith(
                                  color: foreground,
                                  shadows: _outline(outlineColor),
                                ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (facts.isNotEmpty)
                        Text(
                          facts,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: foreground,
                            shadows: _outline(outlineColor),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 6),
                      HomeActivityIndex(
                        waterbodyId: waterbody.id,
                        latitude: waterbody.latitude,
                        longitude: waterbody.longitude,
                        meanDepthM: waterbody.meanDepthM,
                        color: foreground,
                        textShadows: _outline(outlineColor),
                        compact: !featured,
                      ),
                      if (image != null && bytes != null) ...[
                        const SizedBox(height: 4),
                        // Keep the full licence credit accessible when clipped.
                        Tooltip(
                          message: image.attribution,
                          child: SizedBox(
                            width: double.infinity,
                            child: Text(
                              image.attribution,
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize:
                                    (theme.textTheme.labelSmall?.fontSize ??
                                        11) /
                                    2,
                                color: foreground,
                                shadows: _outline(outlineColor, width: 0.5),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoWaterbodies extends StatelessWidget {
  const new({required this.onMap});

  final VoidCallback onMap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.homeNoWaterbodies),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.map_outlined),
              label: Text(l10n.homeOpenMap),
              onPressed: onMap,
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of weather; a badge with "!" when an official warning is in
/// effect. Opens the full weather.
class _WeatherStrip extends StatelessWidget {
  const new({required this.facts, required this.format, required this.onOpen});

  final WeatherFacts? facts;
  final MeasurementFormatter format;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final now = facts?.forecast?.current;
    final warnings = facts?.alerts?.activeAt(DateTime.now()).length ?? 0;
    final sky = skyOf(now?.symbol);
    final trend = facts?.forecast?.pressureTrend;
    final parts = [
      if (now?.airTemperatureK case final double t) format.temperature(t),
      if (now?.windSpeed case final double w) format.speed(w),
      if (now?.pressurePa case final double p) format.pressure(p),
    ];

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(
                sky?.icon(night: isNight(now?.symbol)) ?? Icons.cloud_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  parts.isEmpty ? l10n.weatherTitle : parts.join(' · '),
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trend != null)
                Icon(switch (trend) {
                  PressureTrend.rising => Icons.trending_up,
                  PressureTrend.steady => Icons.trending_flat,
                  PressureTrend.falling => Icons.trending_down,
                }, size: 20),
              if (warnings > 0) ...[
                const SizedBox(width: 8),
                Badge(
                  label: Text('$warnings'),
                  backgroundColor: colors.danger,
                  child: Tooltip(
                    message: l10n.alertsTitle,
                    child: Icon(Icons.priority_high, color: colors.warning),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
