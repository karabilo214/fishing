import 'package:fishtactix/features/recommendations/data/device_timezone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.fishtactix.app/timezone');
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  test('uses a native system identifier without guessing an offset', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'ianaName');
          return 'Europe/Kyiv';
        });
    expect(await const DeviceTimezone().read(), 'Europe/Kyiv');
  });
  test(
    'retains unknown time zone on channel failure instead of assuming UTC',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'unavailable'),
          );
      expect(await const DeviceTimezone().read(), isNull);
    },
  );
}
