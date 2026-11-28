import 'package:fishtactix/app/app.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    ProviderScope(
      overrides: [
        appEnvironmentProvider.overrideWithValue(AppEnvironment.fromDefines()),
      ],
      child: const FishTactixApp(),
    ),
  );
}
