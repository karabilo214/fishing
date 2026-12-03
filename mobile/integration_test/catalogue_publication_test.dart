import 'package:integration_test/integration_test.dart';

import '../test/features/catalogues/catalogue_widgets_test.dart'
    show cataloguePublicationWidgetTest;

/// Synthetic memory-only catalogue UI; never opens the app's persistent DB.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  cataloguePublicationWidgetTest();
}
