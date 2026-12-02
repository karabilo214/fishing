import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'recognition_fixture.dart';
import 'recognition_ui_fixture.dart';

void main() {
  late RecognitionFixture fixture;
  setUp(() async {
    fixture = RecognitionFixture();
    await fixture.prepare();
  });
  tearDown(() async => await fixture.close());
  testWidgets(
    'explicit one-unit recognition reviews fields before ordinary Save',
    (tester) async {
      final container = await mountRecognitionUi(tester, fixture);
      addTearDown(container.dispose);
      await runRecognitionUi(tester, fixture);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
