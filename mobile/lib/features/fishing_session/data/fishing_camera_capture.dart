import 'dart:io';

import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class FishingCameraCapture {
  const new({required this.image, this.pose});

  static const _channel = MethodChannel('com.fishtactix.app/fishing_camera');

  final XFile image;
  final FishingCameraPose? pose;

  static Future<FishingCameraCapture?> take({
    required String captureLabel,
    required String heightLabel,
    required List<String> heightValues,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>('capture', {
      'capture_label': captureLabel,
      'height_label': heightLabel,
      'height_values': heightValues,
    });
    if (result == null) return null;
    final image = XFile(result['path']! as String, mimeType: 'image/jpeg');
    FishingCameraPose? pose;
    try {
      if (result['pose'] case final Map<Object?, Object?> data) {
        pose = FishingCameraPose.fromJson(data.cast<String, Object?>());
      }
    } on FormatException {
      // Keep the photo available when a sensor cannot provide calibration.
    }
    return FishingCameraCapture(image: image, pose: pose);
  }

  Future<void> removeTemporaryFile() async {
    try {
      await File(image.path).delete();
    } on FileSystemException {
      // The app's cache directory is also managed by Android.
    }
  }
}
