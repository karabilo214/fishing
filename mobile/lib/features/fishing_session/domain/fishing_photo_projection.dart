import 'dart:math' as math;

typedef FramePoint = ({double x, double y});
typedef WaterPoint = ({double eastM, double northM});
typedef PhotoVector = ({double east, double north, double up});
typedef FrameBounds = ({double left, double top, double right, double bottom});

/// Pinhole geometry of the oriented, uncropped photo. Focal lengths and
/// principal point are expressed as fractions of the corresponding frame side.
class FishingPhotoProjection {
  new({
    required this.right,
    required this.up,
    required this.forward,
    required this.focalX,
    required this.focalY,
    required this.center,
  }) {
    if (!focalX.isFinite ||
        !focalY.isFinite ||
        focalX <= 0 ||
        focalY <= 0 ||
        !_withinFrame(center) ||
        !_unit(right) ||
        !_unit(up) ||
        !_unit(forward) ||
        _dot(right, up).abs() > _orthogonalityTolerance ||
        _dot(right, forward).abs() > _orthogonalityTolerance ||
        _dot(up, forward).abs() > _orthogonalityTolerance ||
        _dot(_cross(up, right), forward) < 1 - _orthogonalityTolerance) {
      throw const FormatException('Invalid camera projection.');
    }
  }

  final PhotoVector right;
  final PhotoVector up;
  final PhotoVector forward;
  final double focalX;
  final double focalY;
  final FramePoint center;

  /// The agreed estimate for an ordinary photo taken standing on the bank.
  static const standingBankHeightM = 1.8;
  static const _orthogonalityTolerance = 0.001;

  /// Projects a point on the visible surface of the water. Depth describes
  /// the water column at this horizontal position, not the point to draw.
  FramePoint? project(WaterPoint point, {required double cameraHeightM}) {
    final ray = (east: point.eastM, north: point.northM, up: -cameraHeightM);
    if (!ray.east.isFinite ||
        !ray.north.isFinite ||
        !cameraHeightM.isFinite ||
        cameraHeightM <= 0) {
      return null;
    }
    final distance = _dot(ray, forward);
    if (distance <= 0) return null;
    return (
      x: center.x + focalX * _dot(ray, right) / distance,
      y: center.y - focalY * _dot(ray, up) / distance,
    );
  }

  /// Bounds the projection error for the supplied translation and rotation
  /// errors. If the uncertainty reaches behind the lens, there is no finite
  /// bound. Unknown error must be handled by the caller before projecting.
  FrameBounds? bounds(
    WaterPoint point, {
    required double cameraHeightM,
    required double positionErrorM,
    required double attitudeErrorRadians,
  }) {
    if (!positionErrorM.isFinite ||
        positionErrorM < 0 ||
        !attitudeErrorRadians.isFinite ||
        attitudeErrorRadians < 0 ||
        attitudeErrorRadians >= math.pi) {
      return null;
    }
    if (project(point, cameraHeightM: cameraHeightM) == null) return null;
    final ray = (east: point.eastM, north: point.northM, up: -cameraHeightM);
    final range = math.sqrt(_dot(ray, ray));
    final error =
        positionErrorM + 2 * range * math.sin(attitudeErrorRadians / 2);
    final distance = _dot(ray, forward);
    if (distance <= error) return null;

    ({double low, double high}) interval(double component) {
      final near = distance - error;
      final far = distance + error;
      final low = component - error;
      final high = component + error;
      return (
        low: low / (low < 0 ? near : far),
        high: high / (high < 0 ? far : near),
      );
    }

    final x = interval(_dot(ray, right));
    final y = interval(_dot(ray, up));
    return (
      left: center.x + focalX * x.low,
      top: center.y - focalY * y.high,
      right: center.x + focalX * x.high,
      bottom: center.y - focalY * y.low,
    );
  }

  /// Inverse projection on the water plane. An upward ray or an out-of-frame
  /// coordinate has no visible intercept.
  WaterPoint? waterPoint(FramePoint point, {required double cameraHeightM}) {
    if (!_withinFrame(point) || !cameraHeightM.isFinite || cameraHeightM <= 0) {
      return null;
    }
    final x = (point.x - center.x) / focalX;
    final y = (center.y - point.y) / focalY;
    final upComponent = forward.up + x * right.up + y * up.up;
    if (upComponent >= 0) return null;
    final scale = -cameraHeightM / upComponent;
    final east = scale * (forward.east + x * right.east + y * up.east);
    final north = scale * (forward.north + x * right.north + y * up.north);
    return east.isFinite && north.isFinite
        ? (eastM: east, northM: north)
        : null;
  }

  static bool _withinFrame(FramePoint point) =>
      point.x >= 0 && point.x <= 1 && point.y >= 0 && point.y <= 1;

  static bool _unit(PhotoVector vector) =>
      (math.sqrt(_dot(vector, vector)) - 1).abs() <= _orthogonalityTolerance;

  static double _dot(PhotoVector a, PhotoVector b) =>
      a.east * b.east + a.north * b.north + a.up * b.up;

  static PhotoVector _cross(PhotoVector a, PhotoVector b) => (
    east: a.north * b.up - a.up * b.north,
    north: a.up * b.east - a.east * b.up,
    up: a.east * b.north - a.north * b.east,
  );
}
