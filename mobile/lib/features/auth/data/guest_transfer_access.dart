import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';

typedef GuestTransferIdentity = ({String owner, String? generation});

/// A background engine can expire credentials without changing the UI epoch.
class GuestTransferAccess {
  const new(this.db);
  final AppDatabase db;
  static const _keys = [
    'account',
    'session_generation',
    'session_ending',
    'guest_mode',
  ];
  GuestTransferIdentity? _identity(List<SyncStateData> rows) {
    final values = {for (final row in rows) row.key: row.value};
    if (values.containsKey('session_ending') || values['guest_mode'] != '1') {
      return null;
    }
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      if (account is! Map<String, Object?> || account['id'] is! String) {
        return null;
      }
      return (
        owner: account['id']! as String,
        generation: values['session_generation'],
      );
    } on FormatException {
      return null;
    }
  }

  Future<GuestTransferIdentity?> capture(String owner) async {
    final identity = _identity(
      await (db.select(
        db.syncState,
      )..where((row) => row.key.isIn(_keys))).get(),
    );
    return identity?.owner == owner ? identity : null;
  }

  Stream<bool> watch(GuestTransferIdentity expected) =>
      (db.select(db.syncState)..where((row) => row.key.isIn(_keys)))
          .watch()
          .map((rows) => _identity(rows) == expected);
}
