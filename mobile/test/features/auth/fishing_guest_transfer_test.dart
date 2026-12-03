import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/presentation/guest_data_screen.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const account = Account(
  id: '20000000-0000-4000-8000-000000000001',
  email: 'fixture@example.test',
  emailVerified: true,
  hasPassword: true,
  locale: 'en',
);

class PendingTransfer extends SessionController {
  @override
  SessionState build() => const ConfirmGuestData(account);
}

class BarrierGuest implements GuestDataHandler {
  new(this.db, this.phase);
  final String phase;
  final AppDatabase db;
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> hasData() async => true;
  @override
  Future<void> discard() async {
    if (phase == 'cleanup') {
      entered.complete();
      await release.future;
    }
  }

  @override
  Future<void> transferTo(String userId) async {
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(key: 'partial_transfer', value: userId),
        );
    if (phase == 'transfer') {
      entered.complete();
      await release.future;
    }
  }
}

void main() {
  for (final phase in ['transfer', 'cleanup']) {
    test(
      'epoch change during guest $phase rolls back every earlier write',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final handler = BarrierGuest(db, phase);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            sessionControllerProvider.overrideWith(PendingTransfer.new),
            guestDataHandlersProvider.overrideWithValue([handler]),
          ],
        );
        final subscription = container.listen(
          sessionControllerProvider,
          (_, _) {},
        );
        final pending = container
            .read(sessionControllerProvider.notifier)
            .resolveGuestData(transfer: true);
        await handler.entered.future;
        container.read(sessionEpochProvider.notifier).advance();
        handler.release.complete();
        await pending;
        expect(
          await (db.select(
            db.syncState,
          )..where((r) => r.key.equals('partial_transfer'))).getSingleOrNull(),
          isNull,
        );
        subscription.close();
        container.dispose();
        await db.close();
      },
    );
  }
  for (final loss in ['none', 'epoch', 'background']) {
    final stale = loss != 'none';
    testWidgets(
      'cancel preserves both sessions; choice after context change=$loss',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final now = DateTime.utc(2026, 12, 3, 12);
        final snapshot = FishingInitialSnapshot(
          capturedAt: now,
          sections: {
            for (final key in FishingInitialSnapshot.keys)
              key: FishingConditionSnapshot(
                status: 'no_data',
                reason: 'not_cached',
              ),
          },
        );
        for (final entry in [
          (
            guestUserId,
            '10000000-0000-4000-8000-000000000001',
            'Guest fixture',
          ),
          (
            account.id,
            '10000000-0000-4000-8000-000000000002',
            'Account fixture',
          ),
        ]) {
          final value = FishingSession(
            id: entry.$2,
            ownerId: entry.$1,
            version: 1,
            startedAt: now,
            input: FishingStartInput(placeName: entry.$3),
            initialSnapshot: snapshot,
          );
          await db
              .into(db.fishingSessions)
              .insert(
                FishingSessionsCompanion.insert(
                  ownerId: value.ownerId,
                  id: value.id,
                  status: 'active',
                  payload: jsonEncode(value.toJson()),
                  version: 1,
                  startedAt: now,
                ),
              );
        }
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode(account.toJson()),
              ),
            );
        await db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            sessionControllerProvider.overrideWith(PendingTransfer.new),
            guestDataHandlersProvider.overrideWithValue([
              FishingSessionsGuestData(
                db,
                clock: () => now.add(const Duration(hours: 1)),
              ),
            ]),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await db.close();
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: GuestDataScreen(),
            ),
          ),
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(GuestDataScreen)),
        );
        await tester.tap(find.text(l10n.guestDataTransfer));
        await tester.pumpAndSettle();
        expect(find.text(l10n.fishingTransferTitle), findsOneWidget);
        await tester.tap(find.text(l10n.fishingTransferCancel));
        await tester.pumpAndSettle();
        expect(
          container.read(sessionControllerProvider),
          isA<ConfirmGuestData>(),
        );
        expect(
          (await db.select(db.fishingSessions).get()).where(
            (r) => r.status == 'active',
          ),
          hasLength(2),
        );
        await tester.tap(find.text(l10n.guestDataTransfer));
        await tester.pumpAndSettle();
        if (stale) {
          if (loss == 'epoch') {
            container.read(sessionEpochProvider.notifier).advance();
          } else {
            await db.clearAll();
          }
          await tester.pumpAndSettle();
          expect(find.textContaining('Guest fixture'), findsNothing);
          expect(find.textContaining('Account fixture'), findsNothing);
          await tester.tap(find.text(l10n.fishingTransferCancel));
        } else {
          await tester.tap(
            find.ancestor(
              of: find.textContaining('Guest fixture'),
              matching: find.byType(OutlinedButton),
            ),
          );
        }
        await tester.pumpAndSettle();
        if (stale) {
          expect(
            container.read(sessionControllerProvider),
            isA<ConfirmGuestData>(),
          );
          final retained = await db.select(db.fishingSessions).get();
          expect(retained.where((r) => r.status == 'active'), hasLength(2));
          expect(retained.map((r) => r.ownerId).toSet(), {
            guestUserId,
            account.id,
          });
          return;
        }
        expect(container.read(sessionControllerProvider), isA<SignedIn>());
        final rows = await db.select(db.fishingSessions).get();
        expect(rows, hasLength(2));
        expect(rows.every((r) => r.ownerId == account.id), isTrue);
        final active = rows.singleWhere((r) => r.status == 'active');
        expect(active.id, '10000000-0000-4000-8000-000000000001');
        final completed = FishingSession.fromJson(
          jsonDecode(rows.singleWhere((r) => r.status == 'completed').payload)
              as Map<String, Object?>,
        );
        expect(completed.endedAt, now.add(const Duration(hours: 1)));
        expect(completed.initialSnapshot.toJson(), snapshot.toJson());
        expect(await db.select(db.outbox).get(), isEmpty);
      },
    );
  }
}
