import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tackle_repository_test.dart' show item;

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaOwnerContextProvider.overrideWithValue(
          const MediaOwnerContext(
            ownerId: 'guest',
            cloudAllowed: false,
            sessionEpoch: 1,
          ),
        ),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });
  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const TackleScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    final button = find.text('Save');
    await tester.scrollUntilVisible(
      button,
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('tackle-form-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('guest creates manual tackle without account or network', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Add tackle'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tackle-name')),
      'Offline rod',
    );
    await tester.tap(find.byKey(const ValueKey('tackle-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rods').last);
    await tester.pumpAndSettle();
    await save(tester);
    expect(find.text('Offline rod'), findsOneWidget);
    expect((await db.select(db.tackleItems).get()).single.ownerId, 'guest');
    expect(await db.select(db.outbox).get(), isEmpty);
  });
  testWidgets('editing one field preserves a newer independent field', (
    tester,
  ) async {
    final repo = container.read(tackleRepositoryProvider);
    final value = item('guest');
    await repo.create(value);
    await pump(tester);
    await tester.tap(find.text('Local rod'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('tackle-color')), 'green');
    await repo.update(
      'guest',
      value.id,
      (latest) => latest.change({'manufacturer': 'Remote maker'}),
    );
    await save(tester);
    final saved = (await repo.watch('guest', value.id).first)!;
    expect(saved.data['color'], 'green');
    expect(saved.data['manufacturer'], 'Remote maker');
    await tester.pumpAndSettle();
  });
  testWidgets('archive action preserves explicit intent after remote archive', (
    tester,
  ) async {
    final repo = container.read(tackleRepositoryProvider);
    final value = item('guest');
    await repo.create(value);
    await pump(tester);
    await tester.tap(find.text('Local rod'));
    await tester.pumpAndSettle();
    await repo.update(
      'guest',
      value.id,
      (latest) => latest.change({'archived': true}),
    );
    final button = find.text('Archive');
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('tackle-form-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(button, 400, scrollable: scrollable);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect((await repo.watch('guest', value.id).first)!.archived, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'narrow editor with large text remains scrollable and validates',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pump(tester, textScale: 2);
      await tester.tap(find.text('Add tackle'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(find.textContaining('Enter a name'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
