import 'package:fishing_assistant/core/config/app_environment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defaults to the dev environment when no defines are given', () {
    final environment = AppEnvironment.fromDefines();

    expect(environment.env, AppEnv.dev);
    expect(environment.isProduction, isFalse);
  });
}
