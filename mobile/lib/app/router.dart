import 'package:fishtactix/app/shell/main_shell.dart';
import 'package:fishtactix/app/shell/more_screen.dart';
import 'package:fishtactix/app/shell/section_placeholder.dart';
import 'package:fishtactix/app/splash_screen.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/presentation/forgot_password_screen.dart';
import 'package:fishtactix/features/auth/presentation/guest_data_screen.dart';
import 'package:fishtactix/features/auth/presentation/login_screen.dart';
import 'package:fishtactix/features/auth/presentation/register_screen.dart';
import 'package:fishtactix/features/auth/presentation/reset_password_screen.dart';
import 'package:fishtactix/features/auth/presentation/verify_email_screen.dart';
import 'package:fishtactix/features/auth/presentation/welcome_screen.dart';
import 'package:fishtactix/features/fish_recognition/presentation/fish_recognition_screen.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_screen.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_sync_conflicts.dart';
import 'package:fishtactix/features/home/presentation/home_screen.dart';
import 'package:fishtactix/features/legal/presentation/sources_licenses_screen.dart';
import 'package:fishtactix/features/map/presentation/map_screen.dart';
import 'package:fishtactix/features/media/presentation/media_screen.dart';
import 'package:fishtactix/features/profile/presentation/profile_screen.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_screen.dart';
import 'package:fishtactix/features/trips/presentation/trips_screen.dart';
import 'package:fishtactix/features/weather/presentation/weather_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AppRoutes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const login = '/login';
  static const register = '/register';
  static const forgotPassword = '/forgot-password';
  static const resetPassword = '/reset-password';
  static const verifyEmail = '/verify-email';
  static const guestData = '/guest-data';
  static const home = '/';
  static const map = '/map';
  static const fishing = '/fishing';
  static const fishingConflicts = '/fishing-conflicts';
  static const tackle = '/tackle';
  static const more = '/more';
  static const profile = '/profile';
  static const sources = '/sources';
  static const hallOfFame = '/hall-of-fame';
  static const gallery = '/gallery';
  static const weather = '/weather';
  static const trips = '/trips';
  static const media = '/photos';
  static const species = '/species';
  static const fishRecognition = '/fish-recognition';

  /// The app itself: the navigation tabs and the screens opened from them.
  static const Set<String> app = {
    home,
    map,
    fishing,
    tackle,
    more,
    profile,
    sources,
    hallOfFame,
    gallery,
    weather,
    trips,
    media,
    species,
    fishRecognition,
    fishingConflicts,
  };

  /// Sign-in screens (reachable without an account).
  static const Set<String> signedOut = {
    welcome,
    login,
    register,
    forgotPassword,
    resetPassword,
  };

  /// Where a guest may go: the app itself and the sign-in screens.
  static const Set<String> guest = {
    ...app,
    login,
    register,
    forgotPassword,
    resetPassword,
  };
}

/// Where the session state sends the user (pure; covered by tests).
String? redirectFor(
  SessionState session,
  String location, {
  bool startupComplete = true,
}) => !startupComplete
    ? (location == AppRoutes.splash ? null : AppRoutes.splash)
    : switch (session) {
        SessionLoading() =>
          location == AppRoutes.splash ? null : AppRoutes.splash,
        SignedOut() =>
          AppRoutes.signedOut.contains(location) ? null : AppRoutes.welcome,
        Guest() => AppRoutes.guest.contains(location) ? null : AppRoutes.home,
        ConfirmFishingSession() =>
          location == AppRoutes.fishingConflicts
              ? null
              : AppRoutes.fishingConflicts,
        ConfirmGuestData() =>
          location == AppRoutes.guestData ? null : AppRoutes.guestData,
        AwaitingVerification() =>
          location == AppRoutes.verifyEmail ? null : AppRoutes.verifyEmail,
        SignedIn() =>
          AppRoutes.signedOut.contains(location) ||
                  location == AppRoutes.splash ||
                  location == AppRoutes.verifyEmail ||
                  location == AppRoutes.guestData
              ? AppRoutes.home
              : null,
      };

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<SessionState>(
    ref.read(sessionControllerProvider),
  );
  final startupComplete = ValueNotifier(false);
  ref
    ..onDispose(startupComplete.dispose)
    ..listen(sessionControllerProvider, (_, next) => refresh.value = next)
    ..onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: Listenable.merge([refresh, startupComplete]),
    redirect: (context, state) => redirectFor(
      refresh.value,
      state.uri.path,
      startupComplete: startupComplete.value,
    ),
    routes: [
      GoRoute(
        path: AppRoutes.fishingConflicts,
        builder: (_, _) => const FishingSyncConflictsScreen(),
      ),
      GoRoute(
        path: AppRoutes.fishRecognition,
        builder: (context, state) => const FishRecognitionScreen(),
      ),
      GoRoute(
        path: AppRoutes.species,
        builder: (context, state) => const SpeciesScreen(),
      ),
      GoRoute(
        path: AppRoutes.media,
        builder: (context, state) => const MediaScreen(),
      ),
      GoRoute(
        path: AppRoutes.trips,
        builder: (context, state) => const TripsScreen(),
      ),
      GoRoute(
        path: AppRoutes.splash,
        builder: (_, _) => SplashScreen(
          onAnimationComplete: () => startupComplete.value = true,
        ),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (_, _) => const WelcomeScreen(),
      ),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, _) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (_, _) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.resetPassword,
        builder: (_, state) => ResetPasswordScreen(
          email: state.uri.queryParameters['email'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        builder: (_, _) => const VerifyEmailScreen(),
      ),
      GoRoute(
        path: AppRoutes.guestData,
        builder: (_, _) => const GuestDataScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => MainShell(navigationShell: shell),
        branches: [
          _branch(AppRoutes.home, (_) => const HomeScreen()),
          _branch(AppRoutes.map, (_) => const MapScreen()),
          _branch(AppRoutes.fishing, (_) => const FishingPhotoScreen()),
          _branch(AppRoutes.tackle, (_) => const TackleScreen()),
          _branch(AppRoutes.more, (_) => const MoreScreen()),
        ],
      ),
      // Opened from the weather strip on home; back returns to home.
      GoRoute(
        path: AppRoutes.weather,
        builder: (_, _) => const WeatherScreen(),
      ),
      // Opened from "More" above the navigation bar; back returns to the tab.
      GoRoute(
        path: AppRoutes.sources,
        builder: (_, _) => const SourcesLicensesScreen(),
      ),
      GoRoute(
        path: AppRoutes.profile,
        builder: (_, _) => const ProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.hallOfFame,
        builder: (context, _) => SectionPlaceholder(
          title: AppLocalizations.of(context).hallOfFameTitle,
          icon: Icons.emoji_events_outlined,
        ),
      ),
      GoRoute(
        path: AppRoutes.gallery,
        builder: (context, _) => SectionPlaceholder(
          title: AppLocalizations.of(context).galleryTitle,
          icon: Icons.photo_library_outlined,
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);

  return router;
});

StatefulShellBranch _branch(String path, WidgetBuilder screen) =>
    StatefulShellBranch(
      routes: [GoRoute(path: path, builder: (context, _) => screen(context))],
    );
