import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/theme/theme_mode_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('follows the phone until chosen and remembers the choice', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      return c;
    }

    final first = container();
    expect(first.read(themeModeControllerProvider), ThemeMode.system);
    await first
        .read(themeModeControllerProvider.notifier)
        .select(ThemeMode.dark);

    // A new start reads the saved choice.
    final restarted = container()..read(themeModeControllerProvider);
    await pumpEventQueue();
    expect(restarted.read(themeModeControllerProvider), ThemeMode.dark);

    await restarted
        .read(themeModeControllerProvider.notifier)
        .select(ThemeMode.system);
    expect(await db.select(db.syncState).get(), isEmpty);
  });
}
