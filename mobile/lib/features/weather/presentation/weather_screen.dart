import 'dart:async';
import 'dart:math' as math;

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/alerts_section.dart';
import 'package:fishtactix/features/weather/presentation/forecast_sections.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Full weather (§4, roadmap 2.4.1), opened from the weather strip on the
/// home screen: official warnings, weather, pressure and its change, moon and
/// sun, and how fresh the data is (AC-018). Reads only the local copy;
/// updates it while the screen is in use.
class WeatherScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends ConsumerState<WeatherScreen> {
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final status = ref.watch(weatherControllerProvider);
    final facts = ref.watch(weatherFactsProvider).value;
    final units = ref.watch(displayUnitsProvider).value ?? const DisplayUnits();
    final format = MeasurementFormatter(units: units, l10n: l10n);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.weatherTitle)),
      body: RefreshIndicator(
        onRefresh: () => _controller.refresh(force: true),
        child: ListView(
          // Pull-to-refresh must work even when the content is short.
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            ..._notices(context, status, facts),
            if (facts == null && status.refreshing)
              _Loading(text: l10n.weatherLoading),
            if (facts != null) ...[
              if (facts.alerts case final alerts?) ...[
                AlertsSection(alerts: alerts, now: DateTime.now()),
                const SizedBox(height: 12),
              ],
              _WeatherCard(now: facts.forecast?.current, format: format),
              if (facts.forecast case final forecast?) ...[
                const SizedBox(height: 12),
                HourlyForecast(
                  forecast: forecast,
                  format: format,
                  now: DateTime.now(),
                ),
                const SizedBox(height: 12),
                DailyForecast(
                  forecast: forecast,
                  format: format,
                  now: DateTime.now(),
                ),
              ],
              const SizedBox(height: 12),
              _PressureCard(forecast: facts.forecast, format: format),
              const SizedBox(height: 12),
              _MoonSunCard(astronomy: facts.astronomy),
              const SizedBox(height: 12),
              _Freshness(facts: facts),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _notices(
    BuildContext context,
    WeatherStatus status,
    WeatherFacts? facts,
  ) {
    final l10n = AppLocalizations.of(context);
    final access = status.access;
    if (access != null && access != LocationAccess.granted) {
      return [
        LocationCard(access: access, onAllow: _controller.allow),
        const SizedBox(height: 12),
      ];
    }
    final message = status.positionUnavailable
        ? l10n.weatherPositionUnavailable
        : status.failure != null
        ? l10n.weatherUpdateFailed
        : null;
    if (message == null) {
      return const [];
    }
    return [
      WeatherNotice(icon: Icons.cloud_off_outlined, text: message),
      const SizedBox(height: 12),
    ];
  }
}

/// Asks for the approximate location on an explicit tap (also on home).
class LocationCard extends StatelessWidget {
  const new({required this.access, required this.onAllow, super.key});

  final LocationAccess access;
  final Future<void> Function() onAllow;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final detail = switch (access) {
      LocationAccess.deniedForever => l10n.weatherDeniedForever,
      LocationAccess.serviceDisabled => l10n.weatherServiceDisabled,
      _ => l10n.weatherAllowBody,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.weatherAllowTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(detail, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.my_location),
              label: Text(
                access == LocationAccess.deniedForever ||
                        access == LocationAccess.serviceDisabled
                    ? l10n.weatherOpenSettings
                    : l10n.weatherAllowButton,
              ),
              onPressed: () => unawaited(onAllow()),
            ),
          ],
        ),
      ),
    );
  }
}

class WeatherNotice extends StatelessWidget {
  const new({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(icon, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48),
    child: Column(
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text(text),
      ],
    ),
  );
}

/// When the data was received and from whom (licence attribution).
class _Freshness extends StatelessWidget {
  const new({required this.facts});

  final WeatherFacts facts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final fetched = facts.forecastFetchedAt;
    final stale = facts.isStale(DateTime.now());
    final locale = Localizations.localeOf(context).toLanguageTag();
    final time = fetched == null
        ? l10n.noData
        : _clock(fetched, locale, DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              stale ? Icons.history : Icons.update,
              size: 20,
              color: stale ? theme.colorScheme.error : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                stale
                    ? '${l10n.weatherStale} · ${l10n.weatherUpdated(time)}'
                    : l10n.weatherUpdated(time),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: stale ? theme.colorScheme.error : null,
                ),
              ),
            ),
          ],
        ),
        if (facts.forecast case final forecast?)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 28),
            child: Text(forecast.attribution, style: theme.textTheme.bodySmall),
          ),
      ],
    );
  }

  /// Time today, or date and time for older data.
  static String _clock(DateTime at, String locale, DateTime now) {
    final local = at.toLocal();
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    return sameDay
        ? DateFormat.Hm(locale).format(local)
        : DateFormat.MMMd(locale).add_Hm().format(local);
  }
}

class _WeatherCard extends StatelessWidget {
  const new({required this.now, required this.format});

  final WeatherNow? now;
  final MeasurementFormatter format;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final sky = skyOf(now?.symbol);
    final gust = now?.windGust;
    final direction = now?.windDirectionDeg;
    final humidity = now?.relativeHumidity;
    final locale = Localizations.localeOf(context).toLanguageTag();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  sky?.icon(night: isNight(now?.symbol)) ?? Icons.help_outline,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        format.temperature(now?.airTemperatureK),
                        style: theme.textTheme.displaySmall,
                      ),
                      Text(
                        sky?.label(l10n) ?? l10n.noData,
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.air, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.weatherWind,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  format.speed(now?.windSpeed),
                                  style: theme.textTheme.titleLarge,
                                ),
                              ),
                            ),
                            if (direction != null)
                              Container(
                                constraints: const BoxConstraints(
                                  minWidth: 52,
                                  minHeight: 52,
                                ),
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Transform.rotate(
                                      angle: (direction + 180) * math.pi / 180,
                                      child: const Icon(
                                        Icons.arrow_upward,
                                        size: 20,
                                      ),
                                    ),
                                    Text(
                                      windDirectionLabel(direction, l10n),
                                      style: theme.textTheme.labelMedium,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        if (gust != null)
                          Text(
                            l10n.weatherGust(format.speed(gust)),
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 24, indent: 4, endIndent: 4),
                  Expanded(
                    child: _Fact(
                      icon: Icons.water_drop_outlined,
                      label: l10n.weatherHumidity,
                      value: humidity == null
                          ? l10n.noData
                          : NumberFormat.percentPattern(locale)
                                .format(humidity),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PressureCard extends StatelessWidget {
  const new({required this.forecast, required this.format});

  final ForecastFacts? forecast;
  final MeasurementFormatter format;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final trend = forecast?.pressureTrend;
    final change = forecast?.pressureChange3hPa;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _Fact(
          icon: Icons.speed,
          label: l10n.weatherPressure,
          value: format.pressure(forecast?.current?.pressurePa),
          detail: trend == null || change == null
              ? l10n.pressureTrendUnknown
              : '${trend.label(l10n)}: '
                    '${change > 0 ? '+' : ''}${format.pressure(change)}',
          trailing: trend == null ? null : Icon(trend.icon),
        ),
      ),
    );
  }
}

class _MoonSunCard extends StatelessWidget {
  const new({required this.astronomy});

  final AstronomyFacts? astronomy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final illuminated = astronomy?.moonIlluminated;
    String time(DateTime? at) =>
        at == null ? l10n.noData : DateFormat.Hm(locale).format(at.toLocal());

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.weatherMoonSun, style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            _Fact(
              icon: Icons.brightness_3_outlined,
              label: astronomy?.moonPhase?.label(l10n) ?? l10n.noData,
              value: illuminated == null
                  ? l10n.noData
                  : l10n.moonIlluminated(
                      NumberFormat.percentPattern(locale).format(illuminated),
                    ),
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Fact(
                      icon: Icons.wb_twilight,
                      label: l10n.sunrise,
                      value: time(astronomy?.sunrise),
                    ),
                  ),
                  const VerticalDivider(width: 24, indent: 4, endIndent: 4),
                  Expanded(
                    child: _Fact(
                      icon: Icons.nights_stay_outlined,
                      label: l10n.sunset,
                      value: time(astronomy?.sunset),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.value,
    this.detail,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Icon(icon, size: 28),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodyMedium),
              Text(value, style: theme.textTheme.titleLarge),
              if (detail case final detail?)
                Text(detail, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}
