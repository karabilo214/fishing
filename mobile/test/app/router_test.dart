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
  });
}
