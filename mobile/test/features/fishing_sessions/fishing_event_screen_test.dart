import 'dart:async';

import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fishing_session_screen_test.dart';

class EventLocation implements LocationService {
  new(this.permission);
  final LocationAccess permission;
  final fix = Completer<GridPoint?>();
  int requests = 0;
  int reads = 0;
  @override
  Future<LocationAccess> access() async => permission;
  @override
  Future<LocationAccess> request() async {
    requests++;
    return permission;
  }

  @override
  Future<GridPoint?> current() {
    reads++;
    return fix.future;
  }

  @override
  Future<void> openSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
}

Future<FishingSessionActivity> activity(FishingFixture fixture) async {
  final session = (await fixture.repository.watchActive(guestUserId).first)!;
  return (await fixture.repository
      .watchActivity(guestUserId, session.id)
      .first)!;
}

void fishingEventWidgetTests() {
  late FishingFixture fixture;
  setUp(() async {
    fixture = FishingFixture();
    await fixture.prepare();
  });
  tearDown(() async => await fixture.close());
  testWidgets(
    'one catch adds one bite and journal undo cancels only that catch',
    (tester) async {
      final container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(placeName: 'Marks shore'),
      );
      await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-bite')),
      );
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-catch')),
      );
      await tapFishing(tester, find.byKey(const ValueKey('catch-offer-skip')));
      final committed = await tester.runAsync(() => activity(fixture));
      expect(committed!.events, hasLength(2));
      await tester.pumpAndSettle();
      expect(find.text('Bite marks: 2'), findsOneWidget);
      expect(find.text('Catch marks: 1'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-journal')),
      );
      final undo = find.descendant(
        of: find.byKey(
          ValueKey('fishing-event-row-${committed.events.last.id}'),
        ),
        matching: find.byTooltip('Undo'),
      );
      await tapFishing(tester, undo);
      expect(find.text('Bite marks: 1'), findsOneWidget);
      expect(find.text('Catch marks: 0'), findsOneWidget);
      final saved = (await tester.runAsync(() => activity(fixture)))!;
      expect(saved.events, hasLength(2));
      expect(
        saved.events
            .singleWhere((e) => e.type == FishingEventType.catchMark)
            .deleted,
        isTrue,
      );
      await unmountFishing(tester, container);
    },
  );
  testWidgets(
    'move with denied GPS is durable unknown and never requests permission',
    (tester) async {
      final location = EventLocation(LocationAccess.deniedForever);
      final container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(
          placeName: 'Initial shore',
          point: const GridPoint(50, 20),
        ),
        location: location,
      );
      await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-move')),
      );
      final saved = (await tester.runAsync(() => activity(fixture)))!;
      expect(saved.currentPlace.source, 'reported_unknown');
      expect(saved.currentPlace.point, isNull);
      expect(location.requests, 0);
      expect(location.reads, 0);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-journal')),
      );
      expect(find.text('Coordinates unknown for this mark.'), findsWidgets);
      await tester.tap(find.byTooltip('Undo').last);
      await tester.pumpAndSettle();
      final cancelled = (await tester.runAsync(() => activity(fixture)))!;
      expect(cancelled.currentPlace.point, const GridPoint(50, 20));
      expect(cancelled.events.single.deleted, isTrue);
      await unmountFishing(tester, container);
    },
  );
  testWidgets(
    'delayed permitted fix never delays move or rewrites an earlier bite',
    (tester) async {
      final location = EventLocation(LocationAccess.granted);
      final container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(
          placeName: 'Delayed shore',
          point: const GridPoint(50, 20),
        ),
        location: location,
      );
      await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-move')),
      );
      expect(
        (await tester.runAsync(() => activity(fixture)))!.currentPlace.point,
        isNull,
      );
      expect(location.reads, 1);
      expect(location.requests, 0);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-bite')),
      );
      fixture.now = fixture.now.add(const Duration(seconds: 5));
      location.fix.complete(const GridPoint(51.12, 21.46));
      await tester.pumpAndSettle();
      final saved = (await tester.runAsync(() => activity(fixture)))!;
      expect(saved.currentPlace.point, const GridPoint(51.12, 21.46));
      expect(
        saved.events
            .singleWhere((e) => e.type == FishingEventType.bite)
            .place
            .point,
        isNull,
      );
      expect(saved.biteMarks, 1);
      await unmountFishing(tester, container);
    },
  );
  testWidgets('undo while GPS is pending keeps its tombstone after late fix', (
    tester,
  ) async {
    final location = EventLocation(LocationAccess.granted);
    final container = await mountFishing(
      tester,
      fixture,
      input: FishingStartInput(
        placeName: 'Undo shore',
        point: const GridPoint(50, 20),
      ),
      location: location,
    );
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
    await tapFishing(tester, find.byKey(const ValueKey('fishing-event-move')));
    await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
    await tester.pumpAndSettle();
    location.fix.complete(const GridPoint(51, 21));
    await tester.pumpAndSettle();
    final saved = (await tester.runAsync(() => activity(fixture)))!;
    expect(saved.events.single.deleted, isTrue);
    expect(saved.events.single.place.point, isNull);
    expect(saved.currentPlace.point, const GridPoint(50, 20));
    await unmountFishing(tester, container);
  });
  testWidgets('owner epoch switch blocks late fix and old controls', (
    tester,
  ) async {
    final location = EventLocation(LocationAccess.granted);
    final container = await mountFishing(
      tester,
      fixture,
      input: FishingStartInput(placeName: 'Private events'),
      location: location,
    );
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
    await tapFishing(tester, find.byKey(const ValueKey('fishing-event-move')));
    fixture.epoch++;
    container.read(fixtureAccessProvider.notifier).reenter();
    await tester.pumpAndSettle();
    location.fix.complete(const GridPoint(51, 21));
    await tester.pumpAndSettle();
    expect(find.text('Private events'), findsNothing);
    expect(find.byKey(const ValueKey('fishing-event-bite')), findsNothing);
    final saved = (await tester.runAsync(() => activity(fixture)))!;
    expect(saved.events.single.place.point, isNull);
    await unmountFishing(tester, container);
  });
  testWidgets('event controls wrap on narrow large-text screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mountFishing(
      tester,
      fixture,
      input: FishingStartInput(placeName: 'Narrow events'),
      textScale: 2,
    );
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
    final started = await tester.runAsync(
      () => fixture.repository.watchActive(guestUserId).first,
    );
    expect(started, isNotNull);
    await revealFishing(
      tester,
      find.byKey(const ValueKey('fishing-event-bite')),
    );
    final biteRect = tester.getRect(
      find.byKey(const ValueKey('fishing-event-bite')),
    );
    final baitRect = tester.getRect(
      find.byKey(const ValueKey('fishing-event-bait')),
    );
    expect(biteRect.width, baitRect.width);
    expect(biteRect.height, baitRect.height);
    expect(biteRect.top, baitRect.top);
    await tapFishing(tester, find.byKey(const ValueKey('fishing-event-bait')));
    final baitOnly = await tester.runAsync(() => activity(fixture));
    expect(baitOnly!.biteMarks, 0);
    expect(baitOnly.catchMarks, 0);
    expect(baitOnly.events.single.type, FishingEventType.baitChange);
    await tapFishing(tester, find.byKey(const ValueKey('fishing-event-catch')));
    await tapFishing(tester, find.byKey(const ValueKey('catch-offer-skip')));
    expect(tester.takeException(), isNull);
    expect(find.text('Bite marks: 1'), findsOneWidget);
    await unmountFishing(tester, container);
  });
}

void main() => fishingEventWidgetTests();
