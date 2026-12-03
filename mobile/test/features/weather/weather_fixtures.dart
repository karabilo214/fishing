import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// `GET /weather/forecast` data as the API returns it.
Map<String, Object?> forecastData({double? change3h = -250}) => {
  'location': {'latitude': 61.0, 'longitude': 24.0, 'precision_deg': 0.01},
  'provider': {
    'id': 'met-norway-locationforecast-2.0',
    'licence': 'CC BY 4.0',
    'attribution': 'Weather data from MET Norway',
  },
  'updated_at': '2026-11-30T12:29:09Z',
  'current': {
    'time': '2026-11-30T13:00:00Z',
    'kind': 'forecast',
    'air_temperature_k': 274.65,
    'sea_level_pressure_pa': 102310,
    'wind_speed_m_s': 3.4,
    'wind_gust_m_s': 8.3,
    'wind_direction_deg': 231,
    'relative_humidity': 0.86,
    'cloud_cover': 1,
    'precipitation_next_hour_m': 0.0005,
    'thunder_probability': 0.01,
    'symbol': 'sleet',
  },
  'pressure_change_pa': {
    '3h': change3h,
    '6h': null,
    '12h': null,
    '24h': null,
    '48h': null,
  },
  'hours': <Object?>[],
};

/// `GET /weather/alerts` response as the API returns it.
Map<String, Object?> alertsData({
  bool covered = true,
  List<Map<String, Object?>> alerts = const [],
}) => {
  'data': alerts,
  'meta': {
    'covered_by': [
      if (covered)
        {
          'id': 'fmi-cap-warnings',
          'attribution': 'Warnings: Finnish Meteorological Institute',
        },
    ],
  },
};

/// One warning as the API returns it.
Map<String, Object?> alertData({
  String id = 'urn:fmi:1',
  String level = 'orange',
  String expires = '2026-12-01T22:00:00Z',
}) => {
  'provider': 'fmi-cap-warnings',
  'source_id': id,
  'event': 'wind',
  'event_name': 'Wind',
  'severity': 'severe',
  'certainty': 'Likely',
  'urgency': 'Future',
  'level': level,
  'onset': '2026-11-30T10:00:00Z',
  'expires': expires,
  'area_description': 'Keski-Suomi',
  'texts': {
    'fi': {
      'headline': 'Oranssi tuulivaroitus',
      'description': 'Puuskat 25 m/s.',
      'consequences': null,
      'instruction': null,
    },
    'en': {
      'headline': 'Orange wind warning',
      'description': 'Gusts 25 m/s.',
      'consequences': null,
      'instruction': 'Stay off the lakes.',
    },
  },
  'web': 'https://en.ilmatieteenlaitos.fi/warnings',
  'attribution': 'Warnings: Finnish Meteorological Institute',
  'licence': 'CC BY 4.0',
};

const nearImageUrl = '/waterbodies/w-near/images/photo?v=3063f546cad5';

/// A valid 1×1 PNG, served as the waterbody picture in tests.
final Uint8List pictureBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhg'
  'GAWjR9awAAAABJRU5ErkJggg==',
);

/// The picture as the API serves it.
ResponseBody pictureResponse(RequestOptions _) => ResponseBody.fromBytes(
  pictureBytes,
  200,
  headers: {
    Headers.contentTypeHeader: ['image/webp'],
  },
);

/// `GET /waterbodies/nearby` response: a lake next to the point and one
/// further away.
Map<String, Object?> nearbyData() => {
  'data': [
    {
      'id': 'w-far',
      'name': 'Kyyvesi',
      'names': <String, Object?>{},
      'name_sources': <String, Object?>{},
      'kind': 'lake',
      'area_m2': 128000000,
      'centroid': {'latitude': 61.9, 'longitude': 27.1},
      'distance_m': 14200.0,
      'geometry': {
        'type': 'Point',
        'coordinates': [27.1, 61.9],
      },
      'outline_preview': {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [27.0, 61.8],
              [27.2, 61.8],
              [27.2, 62.0],
              [27.0, 62.0],
              [27.0, 61.8],
            ],
          ],
        ],
      },
      'image': null,
    },
    {
      'id': 'w-near',
      'name': 'Pyhäjärvi',
      'names': <String, Object?>{},
      'name_sources': <String, Object?>{},
      'kind': 'lake',
      'area_m2': 4500000,
      'centroid': {'latitude': 61.01, 'longitude': 24.02},
      'distance_m': 600.0,
      'geometry': null,
      'outline_preview': null,
      'image': {
        'url': nearImageUrl,
        'kind': 'photo',
        'width': 640,
        'height': 360,
        'source': 'wikimedia-commons',
        'author': 'A. Kuvaaja',
        'licence': 'CC BY-SA 3.0',
        'licence_url': null,
        'attribution': 'Photo: A. Kuvaaja, CC BY-SA 3.0, via Wikimedia Commons',
        'captured_on': '2025-07-17',
      },
    },
  ],
};

/// `GET /astronomy` data as the API returns it.
Map<String, Object?> astronomyData(String date) => {
  'date': date,
  'sunrise': '2026-11-30T07:05:39Z',
  'sunset': '2026-11-30T13:19:40Z',
  'polar': null,
  'day_length_s': 22441,
  'moon_illuminated_fraction': 0.585,
  'moon_phase': 'waning_gibbous',
  'method': 'local NOAA solar / Meeus lunar approximation',
};

/// Location without the platform plugin.
class FakeLocation implements LocationService {
  new({this.state = LocationAccess.denied, this.afterRequest, this.point});

  LocationAccess state;
  LocationAccess? afterRequest;
  GridPoint? point;
  int requests = 0;
  int locationSettingsOpened = 0;

  /// What the user does in the system location settings.
  LocationAccess? afterLocationSettings;

  @override
  Future<LocationAccess> access() async => state;

  @override
  Future<LocationAccess> request() async {
    requests++;
    return state = afterRequest ?? state;
  }

  @override
  Future<GridPoint?> current() async => point;

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> openLocationSettings() async {
    locationSettingsOpened++;
    state = afterLocationSettings ?? state;
  }
}
