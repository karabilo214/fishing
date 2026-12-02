import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:flutter_test/flutter_test.dart';

const _account = Account(
  id: 'id',
  email: 'a@example.com',
  emailVerified: true,
  hasPassword: true,
  locale: 'en',
);

void main() {
  test('a ready local session waits for the startup animation once', () {
    for (final session in <SessionState>[
      const SignedOut(),
      const Guest(),
      const SignedIn(_account),
    ]) {
      expect(
        redirectFor(session, AppRoutes.home, startupComplete: false),
        AppRoutes.splash,
      );
      expect(
        redirectFor(session, AppRoutes.splash, startupComplete: false),
        isNull,
      );
      expect(redirectFor(session, AppRoutes.splash), isNot(AppRoutes.splash));
    }
  });

  test('shows the splash while the session is loading', () {
    expect(
      redirectFor(const SessionLoading(), AppRoutes.home),
      AppRoutes.splash,
    );
    expect(redirectFor(const SessionLoading(), AppRoutes.splash), isNull);
  });

  test('keeps signed-out users on the sign-in screens', () {
    expect(redirectFor(const SignedOut(), AppRoutes.home), AppRoutes.welcome);
    expect(
      redirectFor(const SignedOut(), AppRoutes.profile),
      AppRoutes.welcome,
    );
    expect(redirectFor(const SignedOut(), AppRoutes.login), isNull);
    expect(redirectFor(const SignedOut(), AppRoutes.resetPassword), isNull);
  });

  test('lets a guest use the app and reach the sign-in screens', () {
    const session = Guest();
    expect(redirectFor(session, AppRoutes.home), isNull);
    expect(redirectFor(session, AppRoutes.profile), isNull);
    expect(redirectFor(session, AppRoutes.login), isNull);
    expect(redirectFor(session, AppRoutes.register), isNull);
    for (final section in AppRoutes.app) {
      expect(redirectFor(session, section), isNull, reason: section);
    }
    expect(redirectFor(session, AppRoutes.welcome), AppRoutes.home);
    expect(redirectFor(session, AppRoutes.splash), AppRoutes.home);
    expect(redirectFor(session, AppRoutes.verifyEmail), AppRoutes.home);
  });

  test('asks about guest data before anything else', () {
    const session = ConfirmGuestData(_account);
    expect(redirectFor(session, AppRoutes.home), AppRoutes.guestData);
    expect(redirectFor(session, AppRoutes.guestData), isNull);
    expect(
      redirectFor(const SignedIn(_account), AppRoutes.guestData),
      AppRoutes.home,
    );
  });

  test('sends unverified accounts to the code screen only', () {
    const session = AwaitingVerification(_account);
    expect(redirectFor(session, AppRoutes.home), AppRoutes.verifyEmail);
    expect(redirectFor(session, AppRoutes.verifyEmail), isNull);
  });

  test('takes signed-in users away from the sign-in screens', () {
    const session = SignedIn(_account);
    expect(redirectFor(session, AppRoutes.login), AppRoutes.home);
    expect(redirectFor(session, AppRoutes.verifyEmail), AppRoutes.home);
    expect(redirectFor(session, AppRoutes.splash), AppRoutes.home);
    expect(redirectFor(session, AppRoutes.profile), isNull);
    for (final section in AppRoutes.app) {
      expect(redirectFor(session, section), isNull, reason: section);
    }
  });

  test('keeps the app sections behind sign-in or the guest choice', () {
    for (final section in AppRoutes.app) {
      expect(redirectFor(const SignedOut(), section), AppRoutes.welcome);
    }
  });
}
