import 'dart:typed_data';

import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_projected_depth.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_alignment_dialog.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_depth_overlay.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const point = GridPoint(0, 0);
  final alignment = FishingPhotoAlignment(
    point: point,
    heading: 0,
    tilt: 8,
    fieldOfView: 60,
    height: 1.8,
  );
  final depths = DepthGrid(
    waterbodyId: 'fixture',
    status: DepthGrid.pending,
    tiles: [
      DepthGridTile(
        originLon: -.00005,
        originLat: .00045,
        cellLon: .0001,
        cellLat: .0001,
        width: 2,
        height: 1,
        minCm: Uint16List.fromList([180, DepthGrid.noData]),
        maxCm: Uint16List.fromList([250, DepthGrid.noData]),
        quality: Uint8List.fromList([80, 0]),
      ),
    ],
  );

  test('partial depths project through both photo paths', () {
    final pose = FishingCameraPose.fromJson({
      'exposure_ms': 0,
      'latitude': 0,
      'longitude': 0,
      'position_error_m': 1,
      'attitude_error_rad': 0,
      ..._projectionFields(alignment),
    });
    final restored = FishingPhotoAlignment.fromJson(alignment.toJson());
    final manual = projectAlignedFishingDepths(depths, restored, .75);
    final camera = projectFishingDepths(depths, pose);
    expect(manual, hasLength(1));
    expect(camera.single.corners, manual.single.corners);
    expect(manual.single.depth.minM, 1.8);
    expect(manual.single.depth.maxM, 2.5);
    final south = FishingPhotoAlignment(
      point: point,
      heading: 180,
      tilt: 8,
      fieldOfView: 60,
      height: 1.8,
    );
    expect(projectAlignedFishingDepths(depths, south, .75), isEmpty);
  });

  test('waterbody contour can suggest a camera direction through water', () {
    final outline = Outline.fromGeoJson({
      'type': 'Polygon',
      'coordinates': [
        [
          [-.0002, .0001],
          [.0002, .0001],
          [.0002, .003],
          [-.0002, .003],
          [-.0002, .0001],
        ],
      ],
    });
    final heading = FishingPhotoAlignment.suggestedHeading(point, outline);
    expect(heading, 0);
    expect(FishingPhotoAlignment.suggestedHeading(point, null), isNull);
  });

  const openWater = [
    (x: .55, y: .3),
    (x: .95, y: .3),
    (x: .95, y: .9),
    (x: .55, y: .9),
  ];

  test(
    'visible water follows the saved view without changing the camera point',
    () {
      final edited = alignment.withView(tilt: 4, visibleWater: openWater);
      final restored = FishingPhotoAlignment.fromJson(edited.toJson());
      expect(restored.visibleWater, openWater);
      expect(restored.point, alignment.point);
      expect(restored.heading, alignment.heading);
      expect(restored.tilt, 4);
      expect(
        FishingPhotoAlignment.validVisibleWater(openWater.take(2).toList()),
        isFalse,
      );
    },
  );

  test('casting points stay inside the Valma water boundary', () {
    final edited = alignment.withView(
      tilt: 0,
      visibleWater: const [
        (x: .022, y: .524),
        (x: .207, y: .524),
        (x: .318, y: .549),
        (x: .788, y: .571),
        (x: .670, y: .601),
        (x: .591, y: .663),
        (x: .623, y: .702),
        (x: .692, y: .761),
        (x: .656, y: .808),
        (x: .605, y: .965),
        (x: .019, y: .965),
      ],
    );
    final water = Path()
      ..addPolygon(
        edited.visibleWater.map((point) => Offset(point.x, point.y)).toList(),
        true,
      );
    const margin = FishingPhotoAlignment.castingPointInset;
    expect(alignment.castingPoints, isEmpty);
    expect(edited.castingPoints.length, greaterThanOrEqualTo(2));
    expect(edited.castingPoints, isNot(contains((x: .87, y: .82))));
    expect(edited.castingPoints, isNot(contains((x: .66, y: .78))));
    for (final point in edited.castingPoints) {
      final position = Offset(point.x, point.y);
      expect(water.contains(position), isTrue);
      expect(water.contains(position.translate(margin, 0)), isTrue);
      expect(water.contains(position.translate(-margin, 0)), isTrue);
      expect(water.contains(position.translate(0, margin)), isTrue);
      expect(water.contains(position.translate(0, -margin)), isTrue);
    }
  });

  test('a crossing outline cannot define visible water', () {
    expect(
      FishingPhotoAlignment.validVisibleWater(const [
        (x: .1, y: .1),
        (x: .9, y: .8),
        (x: .1, y: .9),
        (x: .85, y: .2),
      ]),
      isFalse,
    );
  });

  test('turning the camera centers a known point along the new heading', () {
    final facingEast = alignment.withView(
      heading: 90,
      tilt: alignment.tilt,
      visibleWater: const [],
    );
    const water = (eastM: 20.0, northM: 0.0);
    final frame = facingEast.projection(.75).project(water, cameraHeightM: 1.8);
    expect(frame?.x, closeTo(.5, 1e-9));
    expect(facingEast.point, point);
    final fartherRight = alignment.withView(
      heading: 70,
      tilt: alignment.tilt,
      visibleWater: const [],
    );
    expect(
      fartherRight.projection(.75).project(water, cameraHeightM: 1.8)!.x,
      greaterThan(.5),
    );
  });

  testWidgets('depth shading stops at the visible water boundary', (
    tester,
  ) async {
    const boundary = ValueKey('water-mask-fixture');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          displayUnitsProvider.overrideWithValue(const AsyncData(null)),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox.square(
                dimension: 100,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: Colors.black),
                    FishingPhotoDepthOverlay(
                      visibleWater: openWater,
                      cells: [
                        (
                          corners: [
                            (x: .1, y: .4),
                            (x: .9, y: .4),
                            (x: .9, y: .7),
                            (x: .1, y: .7),
                          ],
                          depth: DepthCell(minM: 1, maxM: 2, quality: 90),
                          distanceM: 20,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final view = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundary),
    );
    final pixels = await tester.runAsync(() async {
      final image = await view.toImage();
      try {
        return await image.toByteData();
      } finally {
        image.dispose();
      }
    });
    expect(pixels!.getUint8((55 * 100 + 20) * 4), 0);
    expect(pixels.getUint8((55 * 100 + 70) * 4), greaterThan(40));
  });

  testWidgets('entered coordinates drive automatic heading in the dialog', (
    tester,
  ) async {
    FishingPhotoAlignment? saved;
    GridPoint? requested;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await showDialog<FishingPhotoAlignment>(
                context: context,
                builder: (_) => FishingPhotoAlignmentDialog(
                  point: null,
                  previous: null,
                  suggestHeading: (point) async {
                    requested = point;
                    return 270;
                  },
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '10,12');
    await tester.enterText(find.byType(TextFormField).at(1), '20.34');
    await tester.tap(find.widgetWithText(FilledButton, 'Depths'));
    await tester.pumpAndSettle();
    expect(requested, const GridPoint(10.12, 20.34));
    expect(saved?.point, requested);
    expect(saved?.heading, 270);
    expect(saved?.tilt, 8);
  });
}

Map<String, Object?> _projectionFields(FishingPhotoAlignment alignment) {
  final projection = alignment.projection(.75);
  List<double> vector(({double east, double north, double up}) value) => [
    value.east,
    value.north,
    value.up,
  ];
  return {
    'right': vector(projection.right),
    'up': vector(projection.up),
    'forward': vector(projection.forward),
    'focal_x': projection.focalX,
    'focal_y': projection.focalY,
    'center_x': projection.center.x,
    'center_y': projection.center.y,
  };
}
