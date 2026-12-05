import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_place_photo_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_screen.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';
import '../media/media_fixture.dart';

const _sessionId = '10000000-0000-4000-8000-000000000001';
const _photoId = '10000000-0000-4000-8000-000000000002';
const _mediaId = '10000000-0000-4000-8000-000000000003';

double _contrast(Color text, Color background) {
  final a = text.computeLuminance();
  final b = background.computeLuminance();
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

Color _textColor(WidgetTester tester, Finder finder) =>
    tester.renderObject<RenderParagraph>(finder).text.style!.color!;

void main() => fishingPhotoThemeWidgetTests();

void fishingPhotoThemeWidgetTests() {
  for (final entry in {
    'light': AppTheme.light(),
    'dark': AppTheme.dark(),
    'high contrast light': AppTheme.highContrastLight(),
    'high contrast dark': AppTheme.highContrastDark(),
  }.entries) {
    for (final readyPhoto in [false, true]) {
      testWidgets(
        '${entry.key} fishing text follows surface roles, photo=$readyPhoto',
        (tester) async {
          tester.view.physicalSize = const Size(320, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final db = AppDatabase(NativeDatabase.memory());
          final api = FakeAdapter();
          final now = DateTime.utc(2026, 12, 3);
          final session = FishingSession(
            id: _sessionId,
            ownerId: 'guest',
            version: 1,
            startedAt: now,
            input: FishingStartInput(placeName: 'Synthetic place'),
            initialSnapshot: FishingInitialSnapshot(
              capturedAt: now,
              sections: {
                for (final key in FishingInitialSnapshot.keys)
                  key: FishingConditionSnapshot(
                    status: 'no_data',
                    reason: 'not_cached',
                  ),
              },
            ),
          );
          final photo = FishingPlacePhoto(
            ownerId: 'guest',
            id: _photoId,
            sessionId: _sessionId,
            mediaId: _mediaId,
            version: 1,
            localProcessedSha256: 'a' * 64,
            linkedAt: now,
            source: 'camera',
          );
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              apiClientProvider.overrideWithValue(
                ApiClient(Dio()..httpClientAdapter = api),
              ),
              mediaOwnerContextProvider.overrideWithValue(
                const MediaOwnerContext(
                  ownerId: 'guest',
                  cloudAllowed: false,
                  sessionEpoch: 1,
                ),
              ),
              activeFishingSessionProvider.overrideWith(
                (ref, owner) => Stream.value(session),
              ),
              fishingSessionActivityProvider.overrideWith(
                (ref, key) => Stream.value(null),
              ),
              fishingPlacePhotosProvider.overrideWith(
                (ref, key) => Stream.value(readyPhoto ? [photo] : []),
              ),
              fishingPlaceImageProvider.overrideWith(
                (ref, key) async => cleanPhotoFixture(),
              ),
              mediaAssetsProvider.overrideWith(
                (ref, owner) => Stream.value([
                  MediaAsset(
                    id: _mediaId,
                    ownerId: 'guest',
                    purpose: MediaPurpose.waterbody,
                    state: MediaAssetState.ready,
                    createdAt: now,
                    originalPath: null,
                    keepOriginal: false,
                    processed: MediaFileManifest(
                      path: 'synthetic/processed.jpg',
                      mime: 'image/jpeg',
                      width: 8,
                      height: 6,
                      bytes: cleanPhotoFixture().length,
                      sha256: 'a' * 64,
                      targetMet: true,
                    ),
                  ),
                ]),
              ),
              hybridBundleProvider.overrideWith(
                (ref) => Completer<HybridBundle>().future,
              ),
              fishingSpeciesSuggestionsProvider.overrideWith(
                (ref, key) => Stream.value(null),
              ),
            ],
          );
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: entry.value,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: const FishingPhotoScreen(),
              ),
            ),
          );
          try {
            await tester.pumpAndSettle();
            final l = await AppLocalizations.delegate.load(const Locale('en'));
            final scheme = entry.value.colorScheme;
            expect(find.byTooltip(l.fishingPlaceCapture), findsOneWidget);
            for (final label in [
              l.navMore,
              l.fishingEventCatch,
              l.fishingEventBite,
              l.fishingEventBait,
              l.fishingFinishShort,
            ]) {
              final text = find.text(label);
              expect(_textColor(tester, text), scheme.onSurface, reason: label);
              final materials = tester.widgetList<Material>(
                find.ancestor(of: text, matching: find.byType(Material)),
              );
              final background = materials
                  .firstWhere((material) => material.color != null)
                  .color!;
              expect(
                _contrast(
                  scheme.onSurface,
                  Color.alphaBlend(background, scheme.surface),
                ),
                greaterThanOrEqualTo(4.5),
                reason: label,
              );
            }
            if (!readyPhoto) {
              final title = find.text(l.fishingPlaceTitle);
              expect(_textColor(tester, title), scheme.onSurface);
              final gradient = tester
                  .widgetList<Container>(
                    find.ancestor(of: title, matching: find.byType(Container)),
                  )
                  .map((container) => container.decoration)
                  .whereType<BoxDecoration>()
                  .map((decoration) => decoration.gradient)
                  .whereType<LinearGradient>()
                  .first;
              for (final background in gradient.colors) {
                expect(
                  _contrast(scheme.onSurface, background),
                  greaterThanOrEqualTo(4.5),
                );
              }
            } else {
              final cell = find.text('A1');
              expect(_textColor(tester, cell), scheme.onSurface);
              final background = tester
                  .widgetList<Container>(
                    find.ancestor(of: cell, matching: find.byType(Container)),
                  )
                  .map((container) => container.decoration)
                  .whereType<BoxDecoration>()
                  .map((decoration) => decoration.color)
                  .whereType<Color>()
                  .first;
              expect(background.withValues(alpha: 1), scheme.surface);
              for (final photoBackground in [Colors.white, Colors.black]) {
                expect(
                  _contrast(
                    scheme.onSurface,
                    Color.alphaBlend(background, photoBackground),
                  ),
                  greaterThanOrEqualTo(4.5),
                );
              }
              final gate = find.text(l.photoAnalysisGate);
              expect(gate, findsNothing);
              expect(find.text(l.recognitionSignIn), findsOneWidget);
              expect(find.text(l.fishingPlaceAnalyze), findsNothing);
              final frame = tester.getSize(
                find.byKey(const ValueKey('fishing-photo-frame')),
              );
              expect(frame.width / frame.height, closeTo(4 / 3, .001));
              await tester.ensureVisible(
                find.byKey(const ValueKey('photo-analysis-sign-in-info')),
              );
              await tester.tap(
                find.byKey(const ValueKey('photo-analysis-sign-in-info')),
              );
              await tester.pumpAndSettle();
              expect(_textColor(tester, gate), scheme.onSurface);
              await tester.tap(
                find.text(
                  MaterialLocalizations.of(
                    tester.element(find.byType(AlertDialog)),
                  ).closeButtonLabel,
                ),
              );
              await tester.pumpAndSettle();
            }
            expect(api.requests, isEmpty);
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox());
            container.dispose();
            await tester.pumpAndSettle();
            await db.close();
          }
        },
      );
    }
  }
}
