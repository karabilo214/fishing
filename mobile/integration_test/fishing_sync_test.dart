import 'dart:convert';

import 'package:flutter_test/flutter_test.dart' show group;
import 'package:integration_test/integration_test.dart';

import '../test/features/fishing_session/fishing_sync_conflicts_test.dart'
    show fishingSyncConflictTests;
import '../test/features/fishing_session/fishing_sync_resolution_test.dart'
    show fishingSyncResolutionTests;
import '../test/features/fishing_session/fishing_sync_test.dart'
    show fishingSyncTests;

/// Run with FISHING_SYNC_FIXTURE containing the canonical synthetic fixture.
/// No host filesystem, real GPS, account or user SQLite is read on Android.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const source = String.fromEnvironment('FISHING_SYNC_FIXTURE');
  if (source.isEmpty) {
    throw StateError('The synthetic FISHING_SYNC_FIXTURE define is required.');
  }
  Map<String, Object?> fixture() => jsonDecode(source) as Map<String, Object?>;
  group('journal', () => fishingSyncTests(fixtureLoader: fixture));
  group('resolution', () => fishingSyncResolutionTests(fixtureLoader: fixture));
  group('conflict UI', () => fishingSyncConflictTests(fixtureLoader: fixture));
}
