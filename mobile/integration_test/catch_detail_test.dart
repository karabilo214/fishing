import 'package:integration_test/integration_test.dart';

import '../test/features/catches/catch_detail_screen_test.dart'
    show catchDetailWidgetTests;
import '../test/features/catches/catch_photo_ai_screen_test.dart'
    show catchMediaWidgetTests;

/// Synthetic offline catches; no persistent user database or external API.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  catchDetailWidgetTests();
  catchMediaWidgetTests();
}
