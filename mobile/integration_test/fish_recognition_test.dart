import 'package:integration_test/integration_test.dart';

import '../test/features/fish_recognition/fish_recognition_screen_test.dart'
    as scenarios;

/// Memory databases, isolated temporary photos, and intercepted HTTP only.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  scenarios.main();
}
