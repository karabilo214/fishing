import 'package:fishtactix/features/map/presentation/map_actions.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app({
    VoidCallback? onReturn,
    bool locating = false,
    VoidCallback? onLocation,
    Locale locale = const Locale('en'),
  }) => MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Scaffold(
      body: MapActions(
        locating: locating,
        onMyLocation: onLocation ?? () {},
        onReturnToSelection: onReturn,
      ),
    ),
  );

  testWidgets('without a selected waterbody only location is offered', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byIcon(Icons.center_focus_strong), findsNothing);
  });

  testWidgets('return sits below location and never invokes GPS', (
    tester,
  ) async {
    var locations = 0;
    var returns = 0;
    await tester.pumpWidget(
      app(onLocation: () => locations++, onReturn: () => returns++),
    );
    final location = find.byTooltip('My location');
    final selected = find.byTooltip('Return to selected waterbody');
    expect(
      tester.getTopLeft(selected).dy,
      greaterThan(tester.getBottomLeft(location).dy),
    );
    await tester.tap(selected);
    await tester.tap(selected);
    expect(returns, 2);
    expect(locations, 0);
  });

  testWidgets('selected waterbody remains reachable while GPS is pending', (
    tester,
  ) async {
    var returns = 0;
    await tester.pumpWidget(app(locating: true, onReturn: () => returns++));
    await tester.tap(find.byTooltip('Return to selected waterbody'));
    expect(returns, 1);
    final location = find.ancestor(
      of: find.byTooltip('My location'),
      matching: find.byType(FloatingActionButton),
    );
    expect(tester.widget<FloatingActionButton>(location).onPressed, isNull);
  });

  for (final entry in {
    'ru': 'Вернуться к выбранному водоёму',
    'uk': 'Повернутися до вибраної водойми',
    'de': 'Zum ausgewählten Gewässer zurückkehren',
  }.entries) {
    testWidgets('return tooltip is localized in ${entry.key}', (tester) async {
      await tester.pumpWidget(app(locale: Locale(entry.key), onReturn: () {}));
      expect(find.byTooltip(entry.value), findsOneWidget);
    });
  }
}
