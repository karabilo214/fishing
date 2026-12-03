import 'package:integration_test/integration_test.dart';

import '../test/features/fishing_sessions/fishing_summary_screen_test.dart'
    show fishingSummaryWidgetTests;

/// Factual summaries in memory; no persistent user database or live providers.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fishingSummaryWidgetTests();
}
