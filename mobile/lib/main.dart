import 'package:fishing_assistant/app/app.dart';
import 'package:fishing_assistant/core/config/app_environment.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    ProviderScope(
      overrides: [
        appEnvironmentProvider.overrideWithValue(AppEnvironment.fromDefines()),
      ],
      child: const FishingApp(),
    ),
  );
}
