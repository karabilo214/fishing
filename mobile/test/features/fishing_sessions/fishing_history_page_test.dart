import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fishing_session_screen_test.dart';

void main() {
  testWidgets('large history is paged and deleting retains the local record', (
    tester,
  ) async {
    final fixture = FishingFixture();
    await fixture.prepare();
    addTearDown(fixture.close);
    for (var i = 0; i < 25; i++) {
      final result = await fixture.repository.startOrResume(
        'guest',
        FishingStartInput(placeName: 'Saved $i'),
      );
      await fixture.repository.complete('guest', result!.session.id);
      fixture.now = fixture.now.add(const Duration(minutes: 1));
    }
    expect(
      (await fixture.repository.watchAll('guest', limit: 21).first).length,
      21,
    );
    final container = await mountFishing(tester, fixture);
    await revealFishing(tester, find.byTooltip('Next page'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    await revealFishing(tester, find.byTooltip('Previous page'));
    expect(find.text('2'), findsOneWidget);
    await revealFishing(tester, find.text('Saved 0'));
    expect(find.text('Saved 24'), findsNothing);
    final last =
        (await fixture.repository.watchAll('guest', limit: 1, offset: 24).first)
            .single;
    await tapFishing(tester, find.byKey(ValueKey('fishing-delete-${last.id}')));
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    final row = await (fixture.db.select(
      fixture.db.fishingSessions,
    )..where((row) => row.id.equals(last.id))).getSingle();
    expect(row.status, 'deleted');
    expect((await fixture.repository.watchAll('guest').first).length, 24);
    await unmountFishing(tester, container);
  });
}
