import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_sync_conflicts.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _owner = '10000000-0000-4000-8000-000000000001';

class _Session extends SessionController {
  @override
  SessionState build() => const SignedIn(
    Account(
      id: _owner,
      email: 'fixture@example.test',
      emailVerified: true,
      hasPassword: true,
      locale: 'en',
    ),
  );
}

class _NoNetwork extends Fake implements ApiClient {
  Completer<Map<String, dynamic>>? response;
  bool started = false;
  @override
  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    String? idempotencyKey,
    String? accountId,
  }) {
    started = true;
    return response!.future;
  }
}

class _Coordinator extends Fake implements SyncCoordinator {
  @override
  void requestSync() {}
}

class _Access extends Notifier<MediaOwnerContext> {
  @override
  MediaOwnerContext build() => const MediaOwnerContext(
    ownerId: _owner,
    cloudAllowed: true,
    sessionEpoch: 1,
  );
  void reenter() => state = const MediaOwnerContext(
    ownerId: _owner,
    cloudAllowed: true,
    sessionEpoch: 2,
  );
}

final _access = NotifierProvider<_Access, MediaOwnerContext>(_Access.new);

void main() => fishingSyncConflictTests();

void fishingSyncConflictTests({
  Map<String, Object?> Function()? fixtureLoader,
}) {
  late AppDatabase db;
  late ProviderContainer container;
  late _NoNetwork api;
  late Map<String, Object?> fixture;
  Map<String, Object?> value(String name) =>
      fishingObject(jsonDecode(jsonEncode(fixture[name])));
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    fixture =
        fixtureLoader?.call() ??
        fishingObject(
          jsonDecode(
            File('../backend/tests/Fixtures/fishing-sync-v1.json')
                .readAsStringSync(),
          ),
        );
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': _owner}),
          ),
        );
    final sessionId = fixture['session_id']! as String;
    final eventId = fixture['event_id']! as String;
    await installFishingWire(
      db,
      _owner,
      fishingSessionEntity,
      sessionId,
      value('session'),
    );
    final local = value('event');
    final remote = value('event');
    fishingObject(fishingObject(local['catch_details'])['input'])['quantity'] =
        2;
    fishingObject(fishingObject(remote['catch_details'])['input'])['quantity'] =
        3;
    await installFishingWire(db, _owner, fishingEventEntity, eventId, local);
    await db
        .into(db.fishingSyncRecords)
        .insert(
          FishingSyncRecordsCompanion.insert(
            ownerId: _owner,
            entity: fishingEventEntity,
            recordId: eventId,
            payload: jsonEncode(local),
            updatedAt: DateTime.utc(2026),
            conflict: Value(
              jsonEncode({
                'baseline': value('event'),
                'local': local,
                'remote': remote,
                'server_version': 2,
                'fields': ['input.quantity'],
              }),
            ),
          ),
        );
    api = _NoNetwork();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(api),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
        sessionControllerProvider.overrideWith(_Session.new),
        syncCoordinatorProvider.overrideWithValue(_Coordinator()),
        mediaOwnerContextProvider.overrideWith((ref) => ref.watch(_access)),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });
  Future<void> show(
    WidgetTester tester, {
    bool large = false,
    bool notice = false,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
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
          home: notice
              ? const Scaffold(body: FishingSyncConflictNotice())
              : const FishingSyncConflictsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'both disputed quantities are visible and require explicit selection',
    (tester) async {
      await show(tester);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save choices'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(DropdownButtonFormField<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('In the cloud').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save choices'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save choices'));
      for (var attempt = 0; attempt < 50; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('No unresolved changes.').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(
        (await db.select(db.catchDetails).get()).single.payload,
        contains('"quantity":3'),
      );
      expect(
        (await db.select(db.fishingSyncRecords).get()).single.conflict,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('large text and same-owner reentry never reveal stale variants', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await show(tester, large: true);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    container.read(_access.notifier).reenter();
    await tester.pumpAndSettle();
    expect(find.text('2'), findsNothing);
    expect(find.text('3'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets('disposed choice screen cannot commit a late active response', (
    tester,
  ) async {
    final local = value('session');
    final cloud = value('session');
    const cloudId = '20000000-0000-4000-8000-000000000002';
    fishingObject(cloud['session'])['id'] = cloudId;
    await db.customStatement('DELETE FROM fishing_sync_records');
    await db
        .into(db.fishingSyncRecords)
        .insert(
          FishingSyncRecordsCompanion.insert(
            ownerId: _owner,
            entity: fishingSessionEntity,
            recordId: fixture['session_id']! as String,
            payload: jsonEncode(local),
            updatedAt: DateTime.utc(2026),
            conflict: Value(
              jsonEncode({
                'active_conflict': true,
                'active': {'id': cloudId, 'version': 8, ...cloud},
              }),
            ),
          ),
        );
    api.response = Completer<Map<String, dynamic>>();
    await show(tester);
    await tester.tap(find.byType(FilledButton).first);
    for (var attempt = 0; attempt < 50 && !api.started; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.started, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    fishingObject(cloud['session'])['ended_at'] = '2026-12-03T12:00:00.000Z';
    api.response!.complete({
      'data': {
        'records': [
          {'id': fixture['session_id'], 'version': 1, ...local},
          {'id': cloudId, 'version': 9, ...cloud},
        ],
      },
    });
    await tester.pumpAndSettle();
    expect(
      (await db.select(db.fishingSessions).get()).single.id,
      fixture['session_id'],
    );
    expect(
      (await db.select(db.fishingSyncRecords).get()).single.conflict,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('successful delivery shows retained rejection history '
      'without a current failure', (tester) async {
    await db.customStatement(
      'UPDATE fishing_sync_records SET conflict = NULL, dirty = 0, '
      'op_id = NULL, failure_history = ?',
      [
        jsonEncode([
          {'op_id': 'old', 'data': value('event'), 'code': 'validation_failed'},
        ]),
      ],
    );
    await show(tester);
    expect(find.textContaining('not accepted for delivery'), findsNothing);
    expect(find.text('validation_failed'), findsOneWidget);
    await show(tester, notice: true);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(find.byIcon(Icons.sync_problem), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'failed child stays visible with the API code and retained local data',
    (tester) async {
      await db.customStatement(
        'UPDATE fishing_sync_records SET conflict = NULL, op_id = ?',
        ['synthetic-failed'],
      );
      await db
          .into(db.outbox)
          .insert(
            OutboxCompanion.insert(
              opId: 'synthetic-failed',
              entity: fishingEventEntity,
              recordId: fixture['event_id']! as String,
              action: 'upsert',
              data: jsonEncode(value('event')),
              status: OutboxStatus.failed,
              lastError: const Value('validation_failed'),
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          );
      await show(tester);
      expect(find.textContaining('not accepted for delivery'), findsOneWidget);
      expect(find.text('validation_failed'), findsOneWidget);
      expect(await db.select(db.fishingEvents).get(), hasLength(1));
      expect(find.byType(DropdownButtonFormField<bool>), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'accepted server completion shows preserved times without time choices',
    (tester) async {
      final local = value('session');
      final cloud = value('session');
      fishingObject(local['session'])['ended_at'] = '2026-12-03T11:00:00.000Z';
      fishingObject(cloud['session'])['ended_at'] = '2026-12-03T11:30:00.000Z';
      await db.customStatement('DELETE FROM fishing_sync_records');
      await db
          .into(db.fishingSyncRecords)
          .insert(
            FishingSyncRecordsCompanion.insert(
              ownerId: _owner,
              entity: fishingSessionEntity,
              recordId: fixture['session_id']! as String,
              payload: jsonEncode(local),
              dirty: const Value(false),
              updatedAt: DateTime.utc(2026),
              failureHistory: Value(
                jsonEncode([
                  {
                    'code': 'first_server_completion',
                    'local': local,
                    'remote': cloud,
                    'baseline': value('session'),
                    'server_version': 2,
                    'fields': ['record'],
                  },
                ]),
              ),
            ),
          );
      await db
          .into(db.fishingSyncRecords)
          .insert(
            FishingSyncRecordsCompanion.insert(
              ownerId: _owner,
              entity: fishingEventEntity,
              recordId: fixture['event_id']! as String,
              payload: jsonEncode(value('event')),
              updatedAt: DateTime.utc(2026),
            ),
          );
      await show(tester);
      expect(
        find.textContaining('first finishing time accepted by the server'),
        findsOneWidget,
      );
      expect(find.textContaining('Not synchronised yet.'), findsOneWidget);
      expect(find.byIcon(Icons.sync_problem), findsNothing);
      expect(find.text('Choose which changes to keep.'), findsNothing);
      expect(find.textContaining('11:00'), findsOneWidget);
      expect(find.textContaining('11:30'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<bool>), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Save choices'), findsNothing);
      expect(tester.takeException(), isNull);
      await show(tester, notice: true);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byIcon(Icons.sync_problem), findsNothing);
      expect(find.text('Sync needs your choice'), findsNothing);
      expect(find.textContaining('Finishing time reconciled.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
