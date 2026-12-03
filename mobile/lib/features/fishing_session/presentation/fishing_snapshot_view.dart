import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_format.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class FishingSnapshotView extends ConsumerWidget {
  const new({required this.snapshot, super.key});
  final FishingInitialSnapshot snapshot;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    final labels = {
      'weather': l.weatherTitle,
      'pressure': l.weatherPressure,
      'moon': l.weatherMoonSun,
      'hydrology': l.fishingHydrology,
      'depths': l.fishingDepths,
      'recommendation': l.fishingRecommendation,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.fishingSnapshotTitle,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(l.fishingSnapshotNotice),
        Text(l.fishingCaptured(fishingDate(snapshot.capturedAt, l))),
        for (final key in [
          'weather',
          'pressure',
          'moon',
          'hydrology',
          'depths',
          'recommendation',
        ])
          ExpansionTile(
            key: ValueKey('fishing-snapshot-$key'),
            title: Text(labels[key]!),
            subtitle: Text(
              snapshot.sections[key]?.status == 'cached'
                  ? l.fishingCached
                  : l.noData,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...summary(key, snapshot.sections[key], format, l),
                    if (snapshot.sections[key]?.cachedAt
                        case final DateTime time) ...[
                      Text(l.fishingCachedAt(fishingDate(time, l))),
                      if (!time.isAfter(snapshot.capturedAt))
                        Text(
                          l.fishingAgeAtStart(
                            '${snapshot.capturedAt.difference(time).inMinutes}',
                          ),
                        ),
                    ] else
                      Text(l.fishingCacheTimeUnknown),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }

  List<Widget> summary(
    String key,
    FishingConditionSnapshot? section,
    MeasurementFormatter format,
    AppLocalizations l,
  ) {
    if (section?.status != 'cached' || section?.data == null) {
      return [
        Text(l.noData),
        Text(switch (section?.reason) {
          'scope_unknown' || 'point_unknown' => l.fishingScopeUnknown,
          _ => l.fishingNoMatchingCache,
        }),
      ];
    }
    final data = section!.data!;
    final result = <Widget>[];
    try {
      switch (key) {
        case 'weather':
          final sample = data['sample'];
          if (sample is! Map<String, Object?>) return [Text(l.noData)];
          final now = WeatherNow.fromJson(sample);
          final temperature = format.temperature(now.airTemperatureK);
          final humidity = now.relativeHumidity == null
              ? l.noData
              : NumberFormat.percentPattern(l.localeName)
                    .format(now.relativeHumidity);

          result.addAll([
            Text(l.fishingForecastNotice),
            Text('${l.unitTemperature}: $temperature'),
            Text('${l.weatherWind}: ${format.speed(now.windSpeed)}'),
            Text('${l.weatherHumidity}: $humidity'),
            Text(fishingDate(now.time, l)),
          ]);
          final forecast = data['forecast'];
          if (forecast is Map<String, Object?>) {
            final provider = forecast['provider'];
            if (provider is Map<String, Object?> &&
                provider['attribution'] is String) {
              result.add(Text(provider['attribution']! as String));
            }
          }
        case 'pressure':
          result.addAll([
            Text(l.fishingForecastNotice),
            Text(format.pressure((data['value_pa'] as num?)?.toDouble())),
          ]);
          final provider = data['provider'];
          if (provider is Map<String, Object?> &&
              provider['attribution'] is String) {
            result.add(Text(provider['attribution']! as String));
          }
          final time = data['time'];
          if (time is String && DateTime.tryParse(time) != null) {
            result.add(Text(fishingDate(DateTime.parse(time), l)));
          }
        case 'moon':
          final moon = AstronomyFacts.fromJson(data);
          result.addAll([
            Text(
              l.fishingSourceDate(
                DateFormat.yMd(l.localeName).format(DateTime.parse(moon.date)),
              ),
            ),
            Text(moon.moonPhase?.label(l) ?? l.noData),
            Text(
              l.moonIlluminated(
                moon.moonIlluminated == null
                    ? l.noData
                    : NumberFormat.percentPattern(l.localeName)
                          .format(moon.moonIlluminated),
              ),
            ),
          ]);
          if (moon.method != null) result.add(Text(moon.method!));
        case 'depths':
          final depth = WaterbodyDepths.fromJson(data);
          final mean = format.length(depth.meanDepthM);
          final hint = depth.meanDepthModelled ? ' (${l.depthEstimate})' : '';
          final lower = format.length(depth.deepestMinM);
          final upper = format.length(depth.deepestMaxM);
          result.addAll([
            Text(switch (depth.mode) {
              DepthMode.measured => l.depthModeMeasured,
              DepthMode.general => l.depthModeGeneral,
              DepthMode.none => l.depthModeNone,
            }),
            Text('${l.depthMean}: $mean$hint'),
          ]);
          if (depth.deepestMinM != null && depth.deepestMaxM != null) {
            result.add(Text('${l.depthDeepest}: $lower – $upper'));
          }
          for (final credit in depth.attributions) {
            result.add(Text(credit));
          }
        case 'recommendation':
          final answer = RecommendationAnswer.fromJson(data);
          result.addAll([
            Text(l.fishingSavedRecommendationNotice),
            Text(fishingDate(answer.checkedAt, l)),
            if (answer.regulations != 'allowed')
              Text(
                answer.regulations == 'prohibited'
                    ? l.recProhibited
                    : l.recLegalityUnknown,
              ),
          ]);
          if (answer.advice.isEmpty) result.add(Text(l.recUnavailable));
          for (final advice in answer.advice) {
            result.addAll([
              Text(
                advice.title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(advice.reason),
              for (final warning in advice.warnings) Text(warning),
              if (advice.confidence != null)
                Text(
                  l.recConfidence(
                    NumberFormat(
                      '0.##',
                      l.localeName,
                    ).format(advice.confidence),
                  ),
                ),
            ]);
          }
        default:
          result.add(Text(l.noData));
      }
    } on Object {
      return [Text(l.noData), Text(l.fishingNoMatchingCache)];
    }
    final scope = section.scope;
    final point = scope?['point'];
    if (point is Map<String, Object?> &&
        point['latitude'] is num &&
        point['longitude'] is num) {
      result.add(
        Text(
          l.fishingGridPoint(
            (point['latitude']! as num).toStringAsFixed(2),
            (point['longitude']! as num).toStringAsFixed(2),
          ),
        ),
      );
    }
    return result;
  }
}
