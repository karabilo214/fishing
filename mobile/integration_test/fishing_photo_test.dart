import 'package:integration_test/integration_test.dart';

import '../test/features/fishing_sessions/fishing_photo_screen_test.dart'
    show fishingPhotoWidgetTests;
import '../test/features/fishing_sessions/fishing_photo_stage_test.dart'
    show fishingPhotoStageWidgetTests;
import '../test/features/fishing_sessions/fishing_photo_theme_test.dart'
    show fishingPhotoThemeWidgetTests;
import '../test/features/fishing_sessions/fishing_species_suggestions_test.dart'
    show fishingSuggestedSpeciesWidgetTests;

/// Synthetic images and memory databases; no camera, HTTP or user files.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  fishingPhotoStageWidgetTests();
  fishingPhotoWidgetTests();
  fishingSuggestedSpeciesWidgetTests();
  fishingPhotoThemeWidgetTests();
}
