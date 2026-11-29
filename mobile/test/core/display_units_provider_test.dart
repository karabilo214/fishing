import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class LocalSession extends SessionController {
  @override
  SessionState build() => const Guest();

  void enterAccount(Account account) => state = SignedIn(account);

  void leaveAccount() => state = const SignedOut();
}

void main() {
  test(
    'reacts to local edits and never reuses another account settings',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sessionControllerProvider.overrideWith(LocalSession.new),
        ],
      );
      final subscription = container.listen(displayUnitsProvider, (_, _) {});
      try {
        await db
            .into(db.preferences)
            .insert(
              PreferencesCompanion.insert(
                userId: guestUserId,
                lengthUnit: 'ft',
                distanceUnit: 'mi',
                weightUnit: 'lb',
                temperatureUnit: 'f',
                speedUnit: 'kn',
                pressureUnit: 'inhg',
                version: 0,
              ),
            );
        await pumpEventQueue();
        final guestUnits = container.read(displayUnitsProvider).requireValue!;
        expect(guestUnits.length, 'ft');
        expect(guestUnits.weight, 'lb');
        expect(guestUnits.speed, 'kn');

        await (db.update(db.preferences)
              ..where((p) => p.userId.equals(guestUserId)))
            .write(const PreferencesCompanion(lengthUnit: Value('m')));
        await pumpEventQueue();
        expect(container.read(displayUnitsProvider).requireValue!.length, 'm');

        final session =
            (container.read(sessionControllerProvider.notifier) as LocalSession)
              ..enterAccount(
                const Account(
                  id: 'another-user',
                  email: 'test@example.test',
                  emailVerified: true,
                  hasPassword: true,
                  locale: 'en',
                ),
              );
        // Even while loading, the previous guest settings must not be exposed.
        expect(container.read(displayUnitsProvider).value, isNull);
        await pumpEventQueue();
        expect(container.read(displayUnitsProvider).requireValue, isNull);

        await db
            .into(db.preferences)
            .insert(
              PreferencesCompanion.insert(
                userId: 'another-user',
                lengthUnit: 'm',
                distanceUnit: 'km',
                weightUnit: 'kg',
                temperatureUnit: 'c',
                speedUnit: 'm_s',
                pressureUnit: 'hpa',
                version: 1,
              ),
            );
        await pumpEventQueue();
        final accountUnits = container.read(displayUnitsProvider).requireValue!;
        expect(accountUnits.distance, 'km');
        expect(accountUnits.temperature, 'c');
        expect(accountUnits.pressure, 'hpa');

        session.leaveAccount();
        expect(container.read(displayUnitsProvider).requireValue, isNull);
      } finally {
        subscription.close();
        container.dispose();
        await db.close();
      }
    },
  );
}
