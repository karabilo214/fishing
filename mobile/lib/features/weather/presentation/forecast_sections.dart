import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Hourly forecast for today and tomorrow (spec §4), scrolled sideways.
class HourlyForecast extends StatelessWidget {
  const new({
    required this.forecast,
    required this.format,
    required this.now,
    super.key,
  });

  final ForecastFacts forecast;
  final MeasurementFormatter format;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final hours = forecast.upcoming(now);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.weatherHourly,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            if (hours.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(l10n.weatherNoHourly),
              )
            else
              SizedBox(
                height: 132 * scale,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: hours.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 16),
                  itemBuilder: (context, i) {
                    final h = hours[i];
                    final sky = skyOf(h.symbol);
                    final rain = h.precipitationM;
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          DateFormat.Hm(locale).format(h.time.toLocal()),
                          style: theme.textTheme.labelLarge,
                        ),
                        Icon(
                          sky?.icon(night: isNight(h.symbol)) ?? Icons.remove,
                          color: theme.colorScheme.primary,
                          semanticLabel: sky?.label(l10n),
                        ),
                        AvailableText(
                          format.temperature(
                            h.airTemperatureK,
                            fractionDigits: 0,
                          ),
                          style: theme.textTheme.titleSmall,
                        ),
                        AvailableText(
                          format.speed(h.windSpeed, fractionDigits: 0),
                          style: theme.textTheme.bodySmall,
                        ),
                        AvailableText(
                          rain != null && rain > 0
                              ? format.precipitation(rain)
                              : ' ',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The next days: sky near midday, highest and lowest temperature, strongest
/// wind; the day's precipitation only when every hour of it is known.
class DailyForecast extends StatelessWidget {
  const new({
    required this.forecast,
    required this.format,
    required this.now,
    super.key,
  });

  final ForecastFacts forecast;
  final MeasurementFormatter format;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final days = forecast.days(now);
    if (days.isEmpty) {
      return const SizedBox.shrink();
    }
    final today = DateTime(now.year, now.month, now.day);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.weatherDaily, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            for (final d in days)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        d.date == today
                            ? l10n.weatherToday
                            : DateFormat.MMMEd(locale).format(d.date),
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    Icon(
                      skyOf(d.symbol)?.icon(night: false) ?? Icons.remove,
                      color: theme.colorScheme.primary,
                      semanticLabel: skyOf(d.symbol)?.label(l10n),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AvailableText(
                        l10n.weatherDayRange(
                          format.temperature(d.maxK, fractionDigits: 0),
                          format.temperature(d.minK, fractionDigits: 0),
                        ),
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        AvailableText(
                          format.speed(d.maxWind, fractionDigits: 0),
                          style: theme.textTheme.bodyMedium,
                        ),
                        if (d.precipitationM case final double rain
                            when rain > 0)
                          AvailableText(
                            format.precipitation(rain),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                      ],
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
