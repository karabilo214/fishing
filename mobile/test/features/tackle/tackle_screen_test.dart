import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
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
  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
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
          locale: locale,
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
    final l = AppLocalizations.of(
      tester.element(find.byKey(const ValueKey('tackle-form-list'))),
    );
    final button = find.text(l.tackleSave);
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

  testWidgets(
    'empty tackle uses the common notice and storage help is a popup',
    (tester) async {
      await pump(tester);
      expect(find.byType(InformationNotice), findsOneWidget);
      await tester.tap(find.byTooltip('Add tackle'));
      await tester.pumpAndSettle();
      final l = await AppLocalizations.delegate.load(const Locale('en'));
      expect(find.text(l.tackleLocalNotice), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tackle-storage-info')),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('tackle-form-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('tackle-storage-info')));
      await tester.pumpAndSettle();
      expect(find.text(l.tackleLocalNotice), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'Russian text and composing input retain keyboard language hints',
    (tester) async {
      await pump(tester, locale: const Locale('ru'));
      final l = await AppLocalizations.delegate.load(const Locale('ru'));
      await tester.tap(find.byTooltip(l.tackleAdd));
      await tester.pumpAndSettle();
      final name = find.byKey(const ValueKey('tackle-name'));
      final field = tester.widget<TextField>(name);
      expect(field.hintLocales!.first, const Locale('ru'));
      expect(field.inputFormatters, isNull);
      await tester.showKeyboard(name);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Щука',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        ),
      );
      await tester.pump();
      expect(field.controller!.text, 'Щука');
      await tester.enterText(name, 'Щука — воблер');
      await tester.tap(find.byKey(const ValueKey('tackle-category')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.tackleRods).last);
      await tester.pumpAndSettle();
      await save(tester);
      final rows = await container
          .read(tackleRepositoryProvider)
          .watchAll('guest')
          .first;
      expect(rows.single.name, 'Щука — воблер');
    },
  );
  testWidgets('guest creates manual tackle without account or network', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Add tackle'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tackle-name')),
      'Offline rod',
    );
    await tester.tap(find.byKey(const ValueKey('tackle-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rods').last);
    await tester.pumpAndSettle();
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('tackle-form-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final field in [('min', '1,25'), ('max', '4.5')]) {
      final input = find.byKey(ValueKey('tackle-working-depth-${field.$1}'));
      await tester.scrollUntilVisible(input, 240, scrollable: scrollable);
      await tester.enterText(input, field.$2);
    }
    await save(tester);
    expect(find.text('Offline rod'), findsOneWidget);
    final row = (await db.select(db.tackleItems).get()).single;
    expect(row.ownerId, 'guest');
    expect(container.read(tackleRepositoryProvider).decode(row)?.workingDepth, (
      minM: 1.25,
      maxM: 4.5,
    ));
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
      await tester.tap(find.byTooltip('Add tackle'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(find.textContaining('Enter a name'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
