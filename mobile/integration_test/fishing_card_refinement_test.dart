import 'package:flutter_test/flutter_test.dart' show group;
import 'package:integration_test/integration_test.dart';

import '../test/core/explanation_button_test.dart' show explanationButtonTests;
import '../test/features/fishing_sessions/fishing_photo_screen_test.dart'
    show fishingPhotoWidgetTests;
import '../test/features/fishing_sessions/fishing_photo_theme_test.dart'
    show fishingPhotoThemeWidgetTests;
import '../test/features/fishing_sessions/fishing_session_entry_test.dart'
    show fishingSessionEntryTests;
import '../test/features/fishing_sessions/fishing_session_screen_test.dart'
    show fishingSessionWidgetTests;
import '../test/features/fishing_sessions/fishing_species_suggestions_test.dart'
    show fishingSuggestedSpeciesWidgetTests;
import '../test/features/fishing_sessions/fishing_summary_screen_test.dart'
    show fishingSummaryWidgetTests;
import '../test/features/map/waterbody_details_test.dart'
    show waterbodyDetailsTests;
import '../test/features/photo_analysis/photo_analysis_panel_test.dart'
    show photoAnalysisPanelTests;

/// Memory SQLite, synthetic media and fake HTTP; no camera or user database.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  group('card', waterbodyDetailsTests);
  group('session entry', fishingSessionEntryTests);
  group('more', fishingSessionWidgetTests);
  group('summary', fishingSummaryWidgetTests);
  group('help', explanationButtonTests);
  group('fishing', fishingPhotoWidgetTests);
  group('photo theme', fishingPhotoThemeWidgetTests);
  group('species', fishingSuggestedSpeciesWidgetTests);
  group('photo analysis', photoAnalysisPanelTests);
}
