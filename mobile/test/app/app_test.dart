import 'package:fishtactix/app/app.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app() => ProviderScope(
  overrides: [
    appEnvironmentProvider.overrideWithValue(
      const AppEnvironment(
        env: AppEnv.dev,
        apiBaseUrl: 'http://localhost/api/v1',
      ),
    ),
  ],
  child: const FishTactixApp(),
);

void main() {
  testWidgets('starts on the home screen', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('FishTactix'), findsOneWidget);
    expect(
      find.text('Your fishing assistant is getting ready.'),
      findsOneWidget,
    );
  });

  testWidgets('is translated into Russian', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ru')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(
      find.text('Ваш помощник рыбака готовится к работе.'),
      findsOneWidget,
    );
  });
}
