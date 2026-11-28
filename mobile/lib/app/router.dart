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
import 'package:fishtactix/features/home/presentation/home_screen.dart';
import 'package:fishtactix/features/profile/presentation/profile_screen.dart';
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
  static const profile = '/profile';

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
    home,
    profile,
    login,
    register,
    forgotPassword,
    resetPassword,
  };
}

/// Where the session state sends the user (pure; covered by tests).
String? redirectFor(SessionState session, String location) => switch (session) {
  SessionLoading() => location == AppRoutes.splash ? null : AppRoutes.splash,
  SignedOut() =>
    AppRoutes.signedOut.contains(location) ? null : AppRoutes.welcome,
  Guest() => AppRoutes.guest.contains(location) ? null : AppRoutes.home,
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
  ref
    ..listen(sessionControllerProvider, (_, next) => refresh.value = next)
    ..onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    redirect: (context, state) => redirectFor(refresh.value, state.uri.path),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashScreen()),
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
      GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
      GoRoute(
        path: AppRoutes.profile,
        builder: (_, _) => const ProfileScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);

  return router;
});
