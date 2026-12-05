import 'package:fishtactix/core/units/depth_range.dart';
import 'package:fishtactix/features/bite_index/domain/activity_weather_facts.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_context.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// Shared boundary used by the home card, waterbody forecast and live session.
Map<String, Object?> activityForecastInputs(
  DateTime now, {
  double? latitude,
  double? longitude,
  double? waterTemperatureK,
  double? meanDepthM,
  String? waterTemperatureLayer,
  ForecastFacts? forecast,
  DepthRange? workingDepth,
  Map<String, Object?> historyFacts = const {},
}) =>
    currentActivityFacts(
        now,
        latitude: latitude,
        longitude: longitude,
        waterTemperatureK: waterTemperatureK,
        meanDepthM: meanDepthM,
        environment: {
          ...activityWeatherFacts(forecast, now),
          'water_temperature_layer': waterTemperatureLayer,
          if (workingDepth != null)
            'working_depth_m': depthRangeJson(workingDepth),
        },
      )
      ..addAll(experienceContext(now, latitude))
      ..addAll(historyFacts);
