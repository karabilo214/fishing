import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_feedback_repository.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_feedback_control.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

const _target = '20000000-0000-5000-8000-000000000001';

class _Repository extends Mock implements RecommendationFeedbackRepository;

class _Coordinator implements SyncCoordinator {
  int calls = 0;
  @override
  void requestSync() => calls++;
  @override
  Future<void> syncNow() async {}
  @override
  void dispose() {}
}

void main() {
  testWidgets('a tap delegates the approved choice and requests sync', (
    tester,
  ) async {
    final repository = _Repository();
    final coordinator = _Coordinator();
    when(() => repository.watch('owner', _target))
        .thenAnswer((_) => Stream.value(null));
    when(() => repository.choose('owner', _target, 'helped'))
        .thenAnswer((_) async {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recommendationOwnerProvider.overrideWithValue('owner'),
          recommendationFeedbackRepositoryProvider.overrideWithValue(
            repository,
          ),
          syncCoordinatorProvider.overrideWithValue(coordinator),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RecommendationFeedbackControl(owner: 'owner', id: _target),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    expect(find.text('Helped'), findsOneWidget);
    expect(find.text('Did not help'), findsOneWidget);
    expect(find.text('Not tried'), findsOneWidget);
    await tester.tap(find.text('Helped'));
    await tester.pumpAndSettle();
    verify(() => repository.choose('owner', _target, 'helped')).called(1);
    expect(coordinator.calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final language in ['en', 'de', 'ru', 'uk']) {
    testWidgets('large $language choices fit a narrow screen', (tester) async {
      final repository = _Repository();
      when(() => repository.watch('owner', _target))
          .thenAnswer((_) => Stream.value(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            recommendationOwnerProvider.overrideWithValue('owner'),
            recommendationFeedbackRepositoryProvider.overrideWithValue(
              repository,
            ),
          ],
          child: MaterialApp(
            locale: Locale(language),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: SizedBox(
                  width: 280,
                  child: RecommendationFeedbackControl(
                    owner: 'owner',
                    id: _target,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ChoiceChip), findsNWidgets(3));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
