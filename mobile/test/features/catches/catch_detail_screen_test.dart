import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/catches/presentation/catch_detail_editor.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../fishing_sessions/fishing_session_screen_test.dart';

Future<void> revealCatch(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  if (finder.evaluate().isEmpty) {
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(0);
    await tester.pumpAndSettle();
  }
  await revealFishing(tester, finder);
  // enterText focuses EditableText itself; a prior synthetic tap can race
  // Android keyboard metrics and dispose a lazy offscreen field in live tests.
  if (finder.evaluate().single.widget is! TextField) {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }
}

void catchDetailWidgetTests() {
  group('Catch details', () {
    late FishingFixture fixture;
    late CatchRepository catches;
    late String sessionId;
    setUp(() async {
      fixture = FishingFixture();
      await fixture.prepare();
      catches = CatchRepository(
        fixture.db,
        sessions: fixture.repository,
        validateNewCatchPhotos: (_, ids) async {
          if (ids.isNotEmpty) throw const FormatException();
          return [];
        },
        isOwner: (owner) => owner == fixture.owner,
        epoch: () => fixture.epoch,
        clock: () => fixture.now,
      );
      final started = await fixture.repository.startOrResume(
        guestUserId,
        FishingStartInput(placeName: 'Synthetic catch shore'),
      );
      sessionId = started!.session.id;
    });
    tearDown(() async {
      catches.dispose();
      await fixture.close();
    });

    Future<ProviderContainer> editor(
      WidgetTester tester, {
      String? eventId,
      double textScale = 1,
    }) => mountFishing(
      tester,
      fixture,
      catches: catches,
      textScale: textScale,
      child: CatchDetailEditor(
        owner: guestUserId,
        sessionId: sessionId,
        eventId: eventId,
      ),
    );

    testWidgets('editing a quick catch keeps its UUID and unknown facts', (
      tester,
    ) async {
      final id = const Uuid().v4();
      await fixture.repository.recordCatch(guestUserId, sessionId, eventId: id);
      final container = await editor(tester, eventId: id);
      expect(find.text('Unknown'), findsWidgets);
      await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
      final detail = await tester.runAsync(() => catches.read(guestUserId, id));
      expect(detail, isNotNull);
      expect(detail!.eventId, id);
      expect(detail.input.species, isNull);
      expect(detail.input.quantity, isNull);
      expect(detail.input.outcomes, isNull);
      expect(detail.input.caughtAt, isNull);
      final activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      expect(activity!.events, hasLength(1));
      expect(activity.catchMarks, 1);
      expect(activity.biteMarks, 1);
      await unmountFishing(tester, container);
    });

    testWidgets('completed session allows a new catch only on explicit Save', (
      tester,
    ) async {
      await fixture.repository.complete(guestUserId, sessionId);
      final container = await editor(tester);
      var activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      expect(activity!.events, isEmpty);
      await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
      activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      expect(activity!.events, hasLength(1));
      final detail = await tester.runAsync(
        () => catches.read(guestUserId, activity!.events.single.id),
      );
      expect(detail!.input.caughtAt, isNull);
      expect(detail.input.photoIds, isEmpty);
      await unmountFishing(tester, container);
    });

    testWidgets('leaving a new catch form creates no mark or detail', (
      tester,
    ) async {
      final container = await editor(tester);
      await unmountFishing(tester, container);
      final activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      await tester.pumpAndSettle();
      expect(activity!.events, isEmpty);
    });

    testWidgets(
      'group total and individual actual measurements remain separate',
      (tester) async {
        final id = const Uuid().v4();
        await fixture.repository.recordCatch(
          guestUserId,
          sessionId,
          eventId: id,
        );
        final container = await editor(tester, eventId: id);
        await tester.enterText(
          find.byKey(const ValueKey('catch-quantity')),
          '4',
        );
        await revealCatch(tester, find.byType(SwitchListTile));
        for (final entry in {
          'catch-retained': '2',
          'catch-released': '1',
          'catch-unknown': '1',
          'catch-group-weight': '2.4',
        }.entries) {
          final field = find.byKey(ValueKey(entry.key));
          await revealCatch(tester, field);
          await tester.enterText(field, entry.value);
        }
        await revealCatch(
          tester,
          find.byKey(const ValueKey('catch-add-individual')),
        );
        final length = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'catch-length-',
              ),
        );
        await revealCatch(tester, length);
        await tester.enterText(length, '0.3');
        final weight = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'catch-weight-',
              ),
        );
        await revealCatch(tester, weight);
        await tester.enterText(weight, '0.2');
        await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
        final detail = await tester.runAsync(
          () => catches.read(guestUserId, id),
        );
        expect(detail!.input.quantity, 4);
        expect(detail.input.outcomes!.sum, 4);
        expect(detail.input.groupTotalWeightKg, 2.4);
        expect(detail.input.individuals.single.actualLengthM, 0.3);
        expect(detail.input.individuals.single.actualWeightKg, 0.2);
        await unmountFishing(tester, container);
      },
    );

    testWidgets('invalid integer remains visible and cannot save a catch', (
      tester,
    ) async {
      final id = const Uuid().v4();
      await fixture.repository.recordCatch(guestUserId, sessionId, eventId: id);
      final container = await editor(tester, eventId: id);
      await tester.enterText(
        find.byKey(const ValueKey('catch-quantity')),
        '1.5',
      );
      await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
      expect(
        await tester.runAsync(() => catches.read(guestUserId, id)),
        isNull,
      );
      expect(find.textContaining('Check the values.'), findsOneWidget);
      await revealCatch(tester, find.byKey(const ValueKey('catch-quantity')));
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('catch-quantity')))
            .controller!
            .text,
        '1.5',
      );
      await unmountFishing(tester, container);
    });

    testWidgets(
      'concurrent changes cause an explicit conflict without overwriting',
      (tester) async {
        final id = const Uuid().v4();
        await fixture.repository.recordCatch(
          guestUserId,
          sessionId,
          eventId: id,
        );
        await catches.save(
          guestUserId,
          sessionId,
          id,
          input: CatchDetailsInput(notes: 'Original'),
          baseVersion: null,
        );
        final container = await editor(tester, eventId: id);
        final existing = await tester.runAsync(
          () => catches.read(guestUserId, id),
        );
        await tester.runAsync(
          () => catches.save(
            guestUserId,
            sessionId,
            id,
            input: CatchDetailsInput(notes: 'Concurrent'),
            baseVersion: existing!.version,
          ),
        );
        await revealCatch(tester, find.byKey(const ValueKey('catch-notes')));
        await tester.enterText(
          find.byKey(const ValueKey('catch-notes')),
          'Stale edit',
        );
        await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
        expect(find.textContaining('This catch changed.'), findsOneWidget);
        expect(
          (await tester.runAsync(() => catches.read(guestUserId, id)))!
              .input
              .notes,
          'Concurrent',
        );
        await unmountFishing(tester, container);
      },
    );

    testWidgets('completed quick catch deletion needs confirmation '
        'and removes only its counts', (tester) async {
      final id = const Uuid().v4();
      await fixture.repository.recordCatch(guestUserId, sessionId, eventId: id);
      await fixture.repository.complete(guestUserId, sessionId);
      final container = await editor(tester, eventId: id);
      await revealCatch(tester, find.byKey(const ValueKey('catch-delete')));
      var activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      expect(activity!.catchMarks, 1);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete catch'));
      await tester.pumpAndSettle();
      activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      expect(activity!.catchMarks, 0);
      expect(activity.biteMarks, 0);
      expect(activity.events.single.deleted, isTrue);
      await unmountFishing(tester, container);
    });

    testWidgets(
      'narrow large text allows known quantity with unknown outcomes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final id = const Uuid().v4();
        await fixture.repository.recordCatch(
          guestUserId,
          sessionId,
          eventId: id,
        );
        final container = await editor(tester, eventId: id, textScale: 2);
        final field = find.byKey(const ValueKey('catch-quantity'));
        await revealCatch(tester, field);
        await tester.enterText(field, '3');
        await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
        expect(tester.takeException(), isNull);
        final detail = await tester.runAsync(
          () => catches.read(guestUserId, id),
        );
        expect(detail!.input.quantity, 3);
        expect(detail.input.outcomes, isNull);
        expect(detail.input.groupTotalWeightKg, isNull);
        await unmountFishing(tester, container);
      },
    );

    testWidgets('removing an individual keeps the next length type state', (
      tester,
    ) async {
      final id = const Uuid().v4();
      await fixture.repository.recordCatch(guestUserId, sessionId, eventId: id);
      await catches.save(
        guestUserId,
        sessionId,
        id,
        input: CatchDetailsInput(
          individuals: [
            CatchIndividualActual(
              id: const Uuid().v4(),
              actualLengthM: 0.3,
              lengthType: 'TL',
            ),
            CatchIndividualActual(
              id: const Uuid().v4(),
              actualLengthM: 0.4,
              lengthType: 'FL',
            ),
          ],
        ),
        baseVersion: null,
      );
      final container = await editor(tester, eventId: id);
      await revealCatch(tester, find.byTooltip('Delete catch').first);
      final dropdown = find.byWidgetPredicate(
        (widget) => widget is DropdownButtonFormField<String>,
      );
      await revealFishing(tester, dropdown.first);
      expect(tester.state<FormFieldState<String>>(dropdown.first).value, 'FL');
      await unmountFishing(tester, container);
    });

    testWidgets('owner epoch change hides the form and prevents stale saves', (
      tester,
    ) async {
      final container = await editor(tester);
      fixture.epoch++;
      container.read(fixtureAccessProvider.notifier).reenter();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('catch-save')), findsNothing);
      expect(find.text('Synthetic catch shore'), findsNothing);
      await unmountFishing(tester, container);
      final activity = await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, sessionId).first,
      );
      await tester.pumpAndSettle();
      expect(activity!.events, isEmpty);
    });
  });
}

void main() => catchDetailWidgetTests();
