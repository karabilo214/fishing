import 'package:fishtactix/core/session/account.dart';

/// Where the user is in the sign-in flow; drives routing.
sealed class SessionState {
  const new();
}

/// Reading the local session at start (only local reads: fast, works offline).
final class SessionLoading extends SessionState {
  const new();
}

final class SignedOut extends SessionState {
  const new();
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
