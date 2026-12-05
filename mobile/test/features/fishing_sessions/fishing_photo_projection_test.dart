import 'dart:math' as math;

import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FishingPhotoProjection portraitNorth() => FishingPhotoProjection(
    right: (east: 1, north: 0, up: 0),
    up: (east: 0, north: 0, up: 1),
    forward: (east: 0, north: 1, up: 0),
    focalX: 0.8,
    focalY: 1,
    center: (x: 0.5, y: 0.5),
  );
  const height = FishingPhotoProjection.standingBankHeightM;

  test('a water point east of center is right and below the horizon', () {
    final point = portraitNorth().project((
      eastM: 2,
      northM: 10,
    ), cameraHeightM: height)!;
    expect(point.x, closeTo(0.66, 1e-9));
    expect(point.y, closeTo(0.68, 1e-9));
    final inversed = portraitNorth().waterPoint(point, cameraHeightM: height)!;
    expect(inversed.eastM, closeTo(2, 1e-9));
    expect(inversed.northM, closeTo(10, 1e-9));
  });

  test(
    'a point behind the camera and rays at or above the horizon are absent',
    () {
      final projection = portraitNorth();
      expect(
        projection.project((eastM: 0, northM: -10), cameraHeightM: height),
        isNull,
      );
      expect(
        projection.waterPoint((x: 0.5, y: 0.5), cameraHeightM: height),
        isNull,
      );
      expect(
        projection.waterPoint((x: 0.5, y: 0.1), cameraHeightM: height),
        isNull,
      );
    },
  );

  test(
    'a centered ray from a pitched camera meets the water at finitary range',
    () {
      final diagonal = math.sqrt(0.5);
      final projection = FishingPhotoProjection(
        right: (east: 1, north: 0, up: 0),
        up: (east: 0, north: diagonal, up: diagonal),
        forward: (east: 0, north: diagonal, up: -diagonal),
        focalX: 0.8,
        focalY: 1,
        center: (x: 0.46, y: 0.54),
      );
      final center = projection.waterPoint(
        projection.center,
        cameraHeightM: height,
      )!;
      expect(center.eastM, 0);
      expect(center.northM, closeTo(height, 1e-9));
    },
  );

  test('rotation and position enlarge the error around the nominal pixel', () {
    final projection = portraitNorth();
    const water = (eastM: 2.0, northM: 10.0);
    final nominal = projection.project(water, cameraHeightM: height)!;
    final exact = projection.bounds(
      water,
      cameraHeightM: height,
      positionErrorM: 0,
      attitudeErrorRadians: 0,
    )!;
    expect(exact, (
      left: nominal.x,
      top: nominal.y,
      right: nominal.x,
      bottom: nominal.y,
    ));
    final uncertain = projection.bounds(
      water,
      cameraHeightM: height,
      positionErrorM: 1,
      attitudeErrorRadians: 0.1,
    )!;
    expect(uncertain.left, lessThan(nominal.x));
    expect(uncertain.top, lessThan(nominal.y));
    expect(uncertain.right, greaterThan(nominal.x));
    expect(uncertain.bottom, greaterThan(nominal.y));
    expect(
      projection.bounds(
        water,
        cameraHeightM: height,
        positionErrorM: 11,
        attitudeErrorRadians: 0.1,
      ),
      isNull,
    );
  });

  test('malformed or mirrored camera bases are rejected', () {
    expect(
      () => FishingPhotoProjection(
        right: (east: -1, north: 0, up: 0),
        up: (east: 0, north: 0, up: 1),
        forward: (east: 0, north: 1, up: 0),
        focalX: 0.8,
        focalY: 1,
        center: (x: 0.5, y: 0.5),
      ),
      throwsFormatException,
    );
  });
}
