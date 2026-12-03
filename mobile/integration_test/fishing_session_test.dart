import 'package:integration_test/integration_test.dart';

import '../test/features/fishing_sessions/fishing_session_screen_test.dart'
    show fishingSessionWidgetTests;

/// Synthetic offline sessions; never opens the app's persistent database.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fishingSessionWidgetTests();
}
