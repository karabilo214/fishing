import 'package:integration_test/integration_test.dart';

import '../test/features/fishing_sessions/fishing_event_screen_test.dart'
    show fishingEventWidgetTests;

/// Synthetic event actions in memory; no persistent app data or live APIs.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fishingEventWidgetTests();
}
