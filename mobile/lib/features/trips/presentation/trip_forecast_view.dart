import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/trips/domain/trip_forecast.dart';
import 'package:fishtactix/features/trips/domain/trip_preview.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class TripForecastView extends ConsumerWidget {
  const new({required this.preview, super.key});
  final TripPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final units = ref.watch(displayUnitsProvider).value;
    final observation = preview;
    final forecast = observation?.afterArrivalForecast;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.tripForecastTitle,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(l10n.tripLongRangeNotice),
        const SizedBox(height: 8),
        if (forecast == null || units == null)
          Text(l10n.tripForecastUnavailable)
        else ...[
          if (observation?.uncertainUntilAt != null)
            Text(l10n.tripForecastUncertainty),
          _Window(forecast, MeasurementFormatter(units: units, l10n: l10n)),
        ],
        if (forecast == null &&
            observation?.stayForecast != null &&
            units != null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l10n.tripStayForecastTitle),
            children: [
              _Window(
                observation!.stayForecast!,
                MeasurementFormatter(units: units, l10n: l10n),
              ),
            ],
          ),
      ],
    );
  }
}

class _Window extends StatelessWidget {
  const new(this.forecast, this.format);
  final TripForecastWindow forecast;
  final MeasurementFormatter format;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    String utc(DateTime value) =>
        DateFormat.yMMMd(l10n.localeName).add_Hms().format(value.toUtc());
    String date(TripLocalDate value) =>
        DateFormat.yMMMd(l10n.localeName).format(value.calendarValue);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.tripTimezone(forecast.timezone)),
        Text(l10n.tripForecastSparse),
        Text(l10n.tripForecastCollected(utc(forecast.collectedAt))),
        if (forecast.days.isEmpty) Text(l10n.tripForecastUnavailable),
        for (final missing in forecast.missingDates)
          Text(
            l10n.tripForecastMissingDates(
              date(missing.start),
              date(missing.lastDate),
            ),
          ),
        for (final day in forecast.days)
          ExpansionTile(
            key: ValueKey('trip-forecast-day-${day.date.iso}'),
            tilePadding: EdgeInsets.zero,
            title: Text(date(day.date)),
            children: [
              for (final sample in day.samples)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(sample.localTime.substring(11)),
                      Text(format.temperature(sample.temperatureK)),
                      Text(
                        '${l10n.weatherWind}: '
                        '${format.speed(sample.windSpeedMps)}',
                      ),
                      Text(
                        '${l10n.weatherPressure}: '
                        '${format.pressure(sample.pressurePa)}',
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(l10n.tripForecastSources),
          children: [
            Text(
              l10n.tripForecastHorizon(
                forecast.firstSampleAt == null
                    ? l10n.noData
                    : utc(forecast.firstSampleAt!),
                forecast.lastSampleAt == null
                    ? l10n.noData
                    : utc(forecast.lastSampleAt!),
              ),
            ),
            for (final provider in forecast.providers) ...[
              const SizedBox(height: 8),
              Text(provider.attribution),
              Text(provider.licence),
              Text(l10n.tripForecastIssued('${utc(provider.issuedAt)} UTC')),
              Text(
                l10n.tripForecastExpires(
                  provider.expiresAt == null
                      ? l10n.noData
                      : '${utc(provider.expiresAt!)} UTC',
                ),
              ),
              Text(
                l10n.tripForecastCadence(
                  provider.cadenceSeconds.isEmpty
                      ? l10n.noData
                      : provider.cadenceSeconds
                            .map(
                              (seconds) => l10n.tripDurationValue(
                                seconds ~/ 86400,
                                seconds ~/ 3600 % 24,
                                seconds ~/ 60 % 60,
                                seconds % 60,
                              ),
                            )
                            .join(', '),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
