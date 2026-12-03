import 'package:flutter_test/flutter_test.dart' show group;
import 'package:integration_test/integration_test.dart';

import '../test/features/photo_analysis/photo_analysis_panel_test.dart'
    show photoAnalysisPanelTests;
import '../test/features/photo_analysis/photo_analysis_repository_test.dart'
    show photoAnalysisRepositoryTests;

/// Synthetic source photos, memory SQLite and fake HTTP; no user files.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  group('repository', photoAnalysisRepositoryTests);
  group('panel', photoAnalysisPanelTests);
}
