import 'package:fishtactix/core/session/account.dart';

/// Where the user is in the sign-in flow; drives routing.
sealed class SessionState {
  const new();
}

/// Reading the local session at start (only local reads: fast, works offline).
final class SessionLoading extends SessionState {
  const new();
}

/// First launch (or after signing out): the welcome screen offers to start
/// right away as a guest or to sign in.
final class SignedOut extends SessionState {
  const new();
}

/// Using the app without an account: local data only, no synchronisation
/// (roadmap 1.6.11).
final class Guest extends SessionState {
  const new();
}

/// Signed in on a phone that has guest data: the user decides whether it
/// moves into the account or is deleted.
final class ConfirmGuestData extends SessionState {
  const new(this.account);

  final Account account;
}

/// Cloud and device both have active fishing: explicit selection is required.
final class ConfirmFishingSession extends SessionState {
  const new(this.account);
  final Account account;
}

/// Signed in, but the email must be confirmed first (ADR-0004).
final class AwaitingVerification extends SessionState {
  const new(this.account);

  final Account account;
}

final class SignedIn extends SessionState {
  const new(this.account);

  final Account account;
}
