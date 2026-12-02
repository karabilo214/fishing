import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/features/tackle/recognition_fixture.dart';
import '../test/features/tackle/recognition_ui_fixture.dart';

/// Synthetic in-memory databases, isolated temporary media and fake HTTP only.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('explicit recognition to review and manual Save stays private', (
    tester,
  ) async {
    final fixture = RecognitionFixture();
    await fixture.prepare();
    final container = await mountRecognitionUi(tester, fixture);
    addTearDown(() async {
      container.dispose();
      await fixture.close();
    });
    await runRecognitionUi(tester, fixture);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
