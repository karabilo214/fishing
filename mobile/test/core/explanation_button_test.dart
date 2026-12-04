import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() => explanationButtonTests();

void explanationButtonTests() {
  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('joined action fits large ${locale.languageCode} text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final l = await AppLocalizations.delegate.load(locale);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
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
          home: Scaffold(
            body: ActionWithExplanation(
              label: l.recognitionSignIn,
              message: l.photoAnalysisGate,
              onPressed: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('joined-action-outline')),
        findsOneWidget,
      );
      expect(find.byType(VerticalDivider), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('related help fits large ${locale.languageCode} text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final l = await AppLocalizations.delegate.load(locale);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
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
          home: Scaffold(
            body: ExplanationLabel(
              label: l.fishingSnapshotTitle,
              message: l.fishingSnapshotNotice,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.fishingSnapshotNotice), findsNothing);
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pumpAndSettle();
      expect(find.text(l.fishingSnapshotNotice), findsOneWidget);
      expect(tester.takeException(), isNull);
      final close = MaterialLocalizations.of(
        tester.element(find.byType(AlertDialog)),
      ).closeButtonLabel;
      await tester.tap(find.text(close));
      await tester.pumpAndSettle();
      expect(find.text(l.fishingSnapshotNotice), findsNothing);
    });
  }
}
