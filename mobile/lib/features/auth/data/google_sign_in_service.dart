import 'package:fishtactix/core/config/app_environment.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Thrown when the user closes the Google account picker.
class GoogleSignInCancelled implements Exception {
  const new();
}

/// Obtains a Google ID token for the backend (audience = Web OAuth client).
abstract interface class GoogleIdTokenSource {
  bool get isConfigured;

  /// Returns an ID token or throws [GoogleSignInCancelled].
  Future<String> idToken();
}

class GoogleSignInService implements GoogleIdTokenSource {
  new(this._serverClientId);

  final String _serverClientId;
  bool _initialised = false;

  @override
  bool get isConfigured => _serverClientId.isNotEmpty;

  @override
  Future<String> idToken() async {
    final signIn = GoogleSignIn.instance;

    if (!_initialised) {
      await signIn.initialize(serverClientId: _serverClientId);
      _initialised = true;
    }

    try {
      final account = await signIn.authenticate();
      final token = account.authentication.idToken;
      if (token == null) {
        throw StateError('Google returned no ID token');
      }
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        throw const GoogleSignInCancelled();
      }
      rethrow;
    }
  }
}

final googleIdTokenSourceProvider = Provider<GoogleIdTokenSource>(
  (ref) => GoogleSignInService(
    ref.watch(appEnvironmentProvider).googleServerClientId,
  ),
);
