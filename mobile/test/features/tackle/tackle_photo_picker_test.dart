import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const missing = '00000000-0000-4000-8000-000000000099';
  testWidgets('missing selected photo can be explicitly removed', (
    tester,
  ) async {
    List<String>? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaOwnerContextProvider.overrideWithValue(
            const MediaOwnerContext(
              ownerId: 'guest',
              cloudAllowed: false,
              sessionEpoch: 1,
            ),
          ),
          mediaAssetsProvider('guest').overrideWith((ref) => Stream.value([])),
          mediaUploadsProvider('guest').overrideWith((ref) => Stream.value({})),
          tackleMediaIntentsProvider('guest')
              .overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.push<List<String>>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const TacklePhotoPicker(selected: [missing]),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final placeholder = find.byKey(
      const ValueKey('tackle-unavailable-photo-$missing'),
    );
    expect(placeholder, findsOneWidget);
    expect(find.text(missing), findsNothing);
    expect(tester.widget<CheckboxListTile>(placeholder).value, isTrue);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(result, [missing]);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(placeholder);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(result, isEmpty);
  });
}
