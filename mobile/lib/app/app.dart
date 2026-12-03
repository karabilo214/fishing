import 'dart:async';

import 'package:fishtactix/app/messenger.dart';
import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/locale/locale_controller.dart';
import 'package:fishtactix/core/sync/media_coordinator.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/sync/tackle_media_coordinator.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/theme/theme_mode_controller.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_lifecycle.dart';
import 'package:fishtactix/features/tackle/data/tackle_recognition_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishTactixApp extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<FishTactixApp> createState() => _FishTactixAppState();
}

class _FishTactixAppState extends ConsumerState<FishTactixApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back to the app is a good moment to exchange changes.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(ref.read(syncCoordinatorProvider).syncNow());
        unawaited(ref.read(mediaCoordinatorProvider).resume());
        unawaited(ref.read(tackleMediaCoordinatorProvider).resume());
        unawaited(ref.read(tackleRecognitionCoordinatorProvider).resume());
        unawaited(ref.read(fishRecognitionCoordinatorProvider).resume());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Creating the coordinator starts sync after sign-in.
    ref
      ..watch(syncCoordinatorProvider)
      ..watch(mediaCoordinatorProvider)
      ..watch(tackleMediaCoordinatorProvider)
      ..watch(tackleRecognitionCoordinatorProvider)
      ..watch(fishRecognitionCoordinatorProvider);

    return FishingAutoLifecycle(
      child: MaterialApp.router(
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        highContrastTheme: AppTheme.highContrastLight(),
        highContrastDarkTheme: AppTheme.highContrastDark(),
        themeMode: ref.watch(themeModeControllerProvider),
        locale: ref.watch(localeControllerProvider),
        // Flutter 3.50 moved Material into the material_ui package: its own
        // delegates are required (the generated list still references the
        // framework ones, which material_ui's MaterialApp does not look up).
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        scaffoldMessengerKey: rootMessengerKey,
        routerConfig: ref.watch(routerProvider),
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}
