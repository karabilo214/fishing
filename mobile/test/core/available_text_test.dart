import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('missing fact rows disappear without hiding available values', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Column(
            children: [
              AvailableText(
                'Temperature: ${AppLocalizations.of(context).noData}',
              ),
              const AvailableText(''),
              const AvailableText('—'),
              const AvailableText('Temperature: 12 °C'),
            ],
          ),
        ),
      ),
    );
    expect(find.textContaining('No data'), findsNothing);
    expect(find.text('Temperature: 12 °C'), findsOneWidget);
  });
}
