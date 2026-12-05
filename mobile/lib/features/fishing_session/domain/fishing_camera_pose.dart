import 'dart:math' as math;

import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';

/// Device-local calibration for exactly one exposure.
class FishingCameraPose {
  new fromJson(Map<String, Object?> data)
    : exposure = DateTime.fromMillisecondsSinceEpoch(
        data['exposure_ms']! as int,
        isUtc: true,
      ),
      latitude = _number(data['latitude']),
      longitude = _number(data['longitude']),
      positionErrorM = _number(data['position_error_m']),
      attitudeErrorRadians = _number(data['attitude_error_rad']),
      cameraHeightM = data.containsKey('camera_height_m')
          ? _height(data['camera_height_m'])
          : FishingPhotoProjection.standingBankHeightM,
      projection = FishingPhotoProjection(
        right: _vector(data['right']),
        up: _vector(data['up']),
        forward: _vector(data['forward']),
        focalX: _number(data['focal_x']),
        focalY: _number(data['focal_y']),
        center: (x: _number(data['center_x']), y: _number(data['center_y'])),
      ) {
    if (latitude.abs() >= 90 ||
        longitude.abs() > 180 ||
        positionErrorM <= 0 ||
        attitudeErrorRadians < 0 ||
        attitudeErrorRadians >= math.pi / 2) {
      throw const FormatException('Invalid capture pose.');
    }
  }

  final DateTime exposure;
  final double latitude;
  final double longitude;
  final double positionErrorM;
  final double attitudeErrorRadians;
  final FishingPhotoProjection projection;
  final double cameraHeightM;

  static double _height(Object? value) {
    final height = _number(value);
    if (height < .5 || height > 5 || (height * 2) % 1 != 0) {
      throw const FormatException('Invalid capture height.');
    }
    return height;
  }

  static double _number(Object? value) {
    if (value is! num || !value.isFinite) {
      throw const FormatException('Invalid capture position.');
    }
    return value.toDouble();
  }

  static PhotoVector _vector(Object? raw) {
    if (raw is! List || raw.length != 3) {
      throw const FormatException('Invalid capture orientation.');
    }
    return (east: _number(raw[0]), north: _number(raw[1]), up: _number(raw[2]));
  }

  static List<double> _components(PhotoVector vector) => [
    vector.east,
    vector.north,
    vector.up,
  ];

  Map<String, Object?> toJson() => {
    'exposure_ms': exposure.millisecondsSinceEpoch,
    'latitude': latitude,
    'longitude': longitude,
    'position_error_m': positionErrorM,
    'attitude_error_rad': attitudeErrorRadians,
    if (cameraHeightM != FishingPhotoProjection.standingBankHeightM)
      'camera_height_m': cameraHeightM,
    'right': _components(projection.right),
    'up': _components(projection.up),
    'forward': _components(projection.forward),
    'focal_x': projection.focalX,
    'focal_y': projection.focalY,
    'center_x': projection.center.x,
    'center_y': projection.center.y,
  };
}
