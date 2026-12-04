import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/media/presentation/media_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repository extends Mock implements MediaRepository;

void main() {
  testWidgets('many private photos use lazy type sliders and icon actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _Repository();
    when(repo.recoverPicker).thenAnswer((_) async {});
    when(() => repo.recoverLocalProcessing('guest')).thenAnswer((_) async {});
    final photos = [
      for (var i = 0; i < 100; i++)
        MediaAsset(
          id: 'photo-$i',
          ownerId: 'guest',
          purpose: MediaPurpose.fish,
          state: MediaAssetState.ready,
          createdAt: DateTime.utc(2026),
          originalPath: null,
          keepOriginal: false,
          processed: const MediaFileManifest(
            path: 'processed.jpg',
            mime: 'image/jpeg',
            width: 800,
            height: 600,
            bytes: 10,
            sha256:
                'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            targetMet: true,
          ),
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaOwnerContextProvider.overrideWithValue(
            const MediaOwnerContext(
              ownerId: 'guest',
              sessionEpoch: 1,
              cloudAllowed: false,
            ),
          ),
          mediaRepositoryProvider.overrideWithValue(repo),
          mediaAssetsProvider.overrideWith(
            (ref, owner) => Stream.value(photos),
          ),
          mediaUploadsProvider.overrideWith((ref, owner) => Stream.value({})),
          mediaKeepOriginalProvider.overrideWith(
            (ref, owner) => Stream.value(true),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(PageView),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(Card).evaluate().length, lessThan(5));
    expect(find.text('1 / 100'), findsOneWidget);
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l.mediaCloudAccount), findsNothing);
    expect(find.text(l.mediaPreviewNotice), findsNothing);
    expect(find.byTooltip(l.mediaDeleteLocal), findsWidgets);
    expect(find.byTooltip(l.mediaCompact), findsWidgets);
    await tester.drag(find.byType(PageView), const Offset(-330, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 100'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
