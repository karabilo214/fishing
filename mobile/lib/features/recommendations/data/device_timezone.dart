import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A system identifier, not an offset guessed from an abbreviation or location.
class DeviceTimezone {
  const new();
  static const _channel = MethodChannel('com.fishtactix.app/timezone');

  Future<String?> read() async {
    try {
      final value = await _channel.invokeMethod<String>('ianaName');
      return value == null || value.isEmpty ? null : value;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

final deviceTimezoneProvider = Provider<DeviceTimezone>(
  (ref) => const DeviceTimezone(),
);
