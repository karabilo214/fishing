import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'prepared copy is a bounded popup with an explicit close button',
    (tester) async {
      final folder = await tester.runAsync(
        () => Directory.systemTemp.createTemp('prepared-copy-'),
      );
      final file = File('${folder!.path}/copy.png');
      await tester.runAsync(
        () => file.writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
          ),
        ),
      );
      addTearDown(() async => await folder.delete(recursive: true));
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
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => PreparedPhotoPreview(
                      file: file,
                      owner: 'guest',
                      epoch: 1,
                    ),
                  ),
                  child: const Text('Preview'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prepared-photo-close')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Preview'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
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
