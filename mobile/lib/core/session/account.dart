/// The signed-in account (server: Auth AccountResource).
class Account {
  const new({
    required this.id,
    required this.email,
    required this.emailVerified,
    required this.hasPassword,
    required this.locale,
    this.deletionScheduledFor,
  });

  factory fromJson(Map<String, Object?> json) => Account(
    id: json['id']! as String,
    email: json['email']! as String,
    emailVerified: json['email_verified']! as bool,
    hasPassword: (json['has_password'] as bool?) ?? true,
    locale: (json['locale'] as String?) ?? 'en',
    deletionScheduledFor: json['deletion_scheduled_for'] == null
        ? null
        : DateTime.parse(json['deletion_scheduled_for']! as String),
  );

  final String id;
  final String email;
  final bool emailVerified;
  final bool hasPassword;
  final String locale;
  final DateTime? deletionScheduledFor;

  Account copyWith({bool? emailVerified}) => Account(
    id: id,
    email: email,
    emailVerified: emailVerified ?? this.emailVerified,
    hasPassword: hasPassword,
    locale: locale,
    deletionScheduledFor: deletionScheduledFor,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'email': email,
    'email_verified': emailVerified,
    'has_password': hasPassword,
    'locale': locale,
    'deletion_scheduled_for': deletionScheduledFor?.toUtc().toIso8601String(),
  };
}
