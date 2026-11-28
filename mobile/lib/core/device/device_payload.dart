import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Device description sent with every sign-in; shown in the account's
/// device list so the user can recognise and revoke sessions.
class DevicePayload {
  const new({required this.name, required this.appVersion});

  final String name;
  final String appVersion;

  Map<String, Object?> toJson() => {
    'name': name,
    'platform': 'android',
    'app_version': appVersion,
  };
}

final devicePayloadProvider = FutureProvider<DevicePayload>((ref) async {
  final android = await DeviceInfoPlugin().androidInfo;
  final package = await PackageInfo.fromPlatform();
  final name = '${android.manufacturer} ${android.model}'.trim();

  return DevicePayload(
    name: name.length > 100 ? name.substring(0, 100) : name,
    appVersion: package.version,
  );
});
