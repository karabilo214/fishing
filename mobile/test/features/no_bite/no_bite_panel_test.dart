import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/data/no_bite_repository.dart';
import 'package:fishtactix/features/no_bite/presentation/no_bite_panel.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const owner = '10000000-0000-4000-8000-000000000001';
void main() {
  late AppDatabase db;
  late FishingSessionRepository sessions;
  late FishingSession session;
  late DateTime now;
  late Dio dio;
  late int calls;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    calls = 0;
    now = DateTime.utc(2026, 12, 4, 10);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner, 'email_verified': true}),
          ),
        );
    sessions = FishingSessionRepository(
      db,
      isOwner: (id) => id == owner,
      epoch: () => 1,
      clock: () => now,
    );
    session = (await sessions.startOrResume(
      owner,
      FishingStartInput(placeName: 'Synthetic shore'),
    ))!.session;
    await (db.update(
      db.fishingSyncRecords,
    )..where((r) => r.ownerId.equals(owner))).write(
      const FishingSyncRecordsCompanion(
        dirty: Value(false),
        serverVersion: Value(1),
      ),
    );
    dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 202,
              data: {
                'data': {
                  'id': '20000000-0000-4000-8000-000000000001',
                  'type': 'ai.no_bite_analysis',
                  'status': 'pending',
                  'result': null,
                  'error': null,
                },
              },
            ),
          );
        },
      ),
    );
  });
  tearDown(() async {
    sessions.dispose();
    dio.close(force: true);
    await db.close();
  });
  Future<void> show(WidgetTester tester, {String language = 'ru'}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(ApiClient(dio)),
          noBiteRepositoryProvider.overrideWith(
            (ref) => NoBiteRepository(
              db,
              ApiClient(dio),
              context: () => ref.read(mediaOwnerContextProvider),
            ),
          ),
          mediaOwnerContextProvider.overrideWithValue(
            const MediaOwnerContext(
              ownerId: owner,
              cloudAllowed: true,
              sessionEpoch: 1,
            ),
          ),
          recommendationClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          locale: Locale(language),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: NoBitePanel(session: session)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }

  testWidgets(
    'hour proposal explains disclosure and dismissal never calls the network',
    (tester) async {
      now = now.add(const Duration(hours: 1));
      await show(tester);
      await tester.pump(const Duration(seconds: 5));
      await tester.runAsync(
        () async =>
            await Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('Подобрать другой вариант ловли?'),
        findsOneWidget,
      );
      expect(find.textContaining('1 единиц'), findsNothing);
      expect(calls, 0);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      await tester.runAsync(
        () async =>
            await Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    },
  );
  testWidgets('manual action waits for explicit consent before POST', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('no-bite-analyze')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(calls, 0);
    await tester.tap(find.text('Подтвердить'));
    for (var i = 0; i < 30 && calls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      await tester.runAsync(
        () async =>
            await Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
  testWidgets('background lifecycle never opens an hour prompt', (
    tester,
  ) async {
    now = now.add(const Duration(hours: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await show(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(find.byType(AlertDialog), findsNothing);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
