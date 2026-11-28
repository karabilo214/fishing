/// Token pair of a signed-in device (docs/adr/0004-authentication.md).
class SessionTokens {
  const new({
    required this.accessToken,
    required this.accessTokenExpiresAt,
    required this.refreshToken,
    required this.refreshTokenExpiresAt,
    required this.deviceId,
  });

  factory fromJson(Map<String, Object?> json) => SessionTokens(
    accessToken: json['access_token']! as String,
    accessTokenExpiresAt: DateTime.parse(
      json['access_token_expires_at']! as String,
    ),
    refreshToken: json['refresh_token']! as String,
    refreshTokenExpiresAt: DateTime.parse(
      json['refresh_token_expires_at']! as String,
    ),
    deviceId: json['device_id']! as String,
  );

  final String accessToken;
  final DateTime accessTokenExpiresAt;
  final String refreshToken;
  final DateTime refreshTokenExpiresAt;
  final String deviceId;

  /// Refresh a little before the real expiry to absorb clock drift.
  bool accessExpiresSoon(DateTime now) =>
      !now.isBefore(accessTokenExpiresAt.subtract(const Duration(seconds: 30)));

  Map<String, Object?> toJson() => {
    'access_token': accessToken,
    'access_token_expires_at': accessTokenExpiresAt.toUtc().toIso8601String(),
    'refresh_token': refreshToken,
    'refresh_token_expires_at': refreshTokenExpiresAt.toUtc().toIso8601String(),
    'device_id': deviceId,
  };
}
