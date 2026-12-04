import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_completion_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_settings.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_status.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _owner = '10000000-0000-4000-8000-000000000002';

class _Access extends Notifier<MediaOwnerContext> {
  @override
  MediaOwnerContext build() => const MediaOwnerContext(
    ownerId: 'guest',
    cloudAllowed: false,
    sessionEpoch: 1,
  );
  void switchAccount(String owner, int epoch) {
    state = MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: owner != 'guest',
      sessionEpoch: epoch,
    );
  }
}

final _accessProvider = NotifierProvider<_Access, MediaOwnerContext>(
  _Access.new,
);

FishingAutoCompletionEvidence _evidence() {
  final digest = 'a' * 64;
  final revision = sha256
      .convert(
        utf8.encode(
          jsonEncode([
            _owner,
            'lake',
            'hydrolakes-v10',
            'synthetic-source',
            digest,
          ]),
        ),
      )
      .toString();
  return FishingAutoCompletionEvidence({
    'schema_version': 'fishing-auto-completion/v1',
    'origin': 'auto_distance',
    'owner_id': 'guest',
    'session_id': _owner,
    'version': 2,
    'run_id': '10000000-0000-4000-8000-000000000003',
    'waterbody_id': _owner,
    'kind': 'lake',
    'basis': 'mapped_source_contour',
    'candidate_at': '2026-12-03T10:00:00Z',
    'observed_at': '2026-12-03T10:30:00Z',
    'received_at': '2026-12-03T10:30:00Z',
    'detected_at': '2026-12-03T10:30:00Z',
    'waiting_seconds': 1800,
    'revision': revision,
    'geometry_sha256': digest,
    'source_id': 'hydrolakes-v10',
    'source_record': 'synthetic-source',
    'distance_m': 1500.0,
    'accuracy_m': 10.0,
    'threshold_m': 1000.0,
  });
}

void main() => fishingAutoUiTests();

void fishingAutoUiTests() {
  late AppDatabase db;
  late FishingAutoCompletionRepository repository;
  late ProviderContainer container;
  late MediaOwnerContext access;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 1,
    );
    repository = FishingAutoCompletionRepository(
      db,
      isOwner: (o) => access.ownerId == o,
      epoch: () => access.sessionEpoch,
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaOwnerContextProvider.overrideWith(
          (ref) => ref.watch(_accessProvider),
        ),
        fishingAutoCompletionRepositoryProvider.overrideWithValue(repository),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    repository.dispose();
    await db.close();
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    bool large = false,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
            child: child!,
          ),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('enabled by default; an explicit change is saved offline', (
    tester,
  ) async {
    await show(tester, const FishingAutoSettingsTile());
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey('fishing-auto-setting')),
          )
          .value,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('fishing-auto-setting')));
    await tester.pumpAndSettle();
    expect(
      (await db.select(db.fishingAutoPreferences).get()).single.enabled,
      isFalse,
    );
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('settings rebind to new owner and same-owner new epoch', (
    tester,
  ) async {
    await repository.setEnabled('guest', false);
    await show(tester, const FishingAutoSettingsTile());
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': _owner}),
          ),
        );
    access = const MediaOwnerContext(
      ownerId: _owner,
      cloudAllowed: true,
      sessionEpoch: 2,
    );
    container
        .read(_accessProvider.notifier)
        .switchAccount(_owner, access.sessionEpoch);
    // Native SQLite can finish after pumpAndSettle sees no scheduled frame.
    for (var attempt = 0; attempt < 50; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      final setting = find.byKey(const ValueKey('fishing-auto-setting'));
      if (setting.evaluate().isNotEmpty &&
          tester.widget<SwitchListTile>(setting).value) {
        break;
      }
    }
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey('fishing-auto-setting')),
          )
          .value,
      isTrue,
    );
    access = const MediaOwnerContext(
      ownerId: _owner,
      cloudAllowed: true,
      sessionEpoch: 3,
    );
    container
        .read(_accessProvider.notifier)
        .switchAccount(_owner, access.sessionEpoch);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fishing-auto-setting')), findsOneWidget);
    await close(tester);
  });

  testWidgets(
    'private evidence shows separate times without hashes or coordinates',
    (tester) async {
      final evidence = _evidence();
      await show(tester, FishingAutoEvidencePanel(evidence: evidence));
      expect(
        find.text(
          'Finished automatically after the confirmed observation period.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('First observed departure'), findsOneWidget);
      expect(find.textContaining('Completion confirmed'), findsOneWidget);
      await tester.tap(find.text('Automatic completion record'));
      await tester.pumpAndSettle();
      expect(find.text('HydroLAKES'), findsOneWidget);
      expect(find.text(evidence.revision), findsNothing);
      expect(
        find.text(evidence.data['geometry_sha256']! as String),
        findsNothing,
      );
      expect(
        evidence.data.keys.where(
          (k) => k.contains('latitude') || k.contains('longitude'),
        ),
        isEmpty,
      );
      await close(tester);
    },
  );

  testWidgets('large text keeps settings and manual-only explanation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await show(tester, const FishingAutoSettingsTile(), large: true);
    expect(find.byKey(const ValueKey('fishing-auto-setting')), findsOneWidget);
    expect(
      find.textContaining('Missing location or a reliable boundary'),
      findsNothing,
    );
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Missing location or a reliable boundary'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
