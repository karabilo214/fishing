import 'package:flutter_test/flutter_test.dart' show group;
import 'package:integration_test/integration_test.dart';

import '../test/features/fishing_session/fishing_auto_completion_test.dart'
    show fishingAutoCompletionTests;
import '../test/features/fishing_session/fishing_auto_coordinator_test.dart'
    show fishingAutoCoordinatorTests;
import '../test/features/fishing_sessions/fishing_auto_ui_test.dart'
    show fishingAutoUiTests;
import '../test/features/fishing_sessions/fishing_foreground_positions_test.dart'
    show fishingForegroundPositionsTests;

/// Synthetic contours/clocks and memory SQLite; no real GPS or user records.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  group('engine', fishingAutoCompletionTests);
  group('coordinator', fishingAutoCoordinatorTests);
  group('positions', fishingForegroundPositionsTests);
  group('ui', fishingAutoUiTests);
}
