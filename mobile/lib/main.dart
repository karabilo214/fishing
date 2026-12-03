import 'package:fishtactix/app/app.dart';
import 'package:fishtactix/app/media_session_bindings.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/observability/error_reporting.dart';
import 'package:fishtactix/core/sync/background_sync.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_resolution.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await const WorkManagerBackgroundSync().initialize();
  final environment = AppEnvironment.fromDefines();

  await runWithErrorReporting(
    environment,
    () => runApp(
      ProviderScope(
        observers: const [ErrorReportingObserver()],
        overrides: [
          appEnvironmentProvider.overrideWithValue(environment),
          fishingAutoRuntimeEnabledProvider.overrideWithValue(true),
          fishingCloudReconciliationEnabledProvider.overrideWithValue(true),
          ...mediaSessionOverrides,
        ],
        child: const FishTactixApp(),
      ),
    ),
  );
}
