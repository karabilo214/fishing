import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter/services.dart';

class MediaImageProfile {
  const new({
    required this.edge,
    required this.targetBytes,
    required this.initialQuality,
    required this.floorQuality,
  });
  final int edge;
  final int targetBytes;
  final int initialQuality;
  final int floorQuality;
  static const version = 'private-image/v1';
  // The named profile selector is shared with the native channel contract.
  // ignore: prefer_constructors_over_static_methods
  static MediaImageProfile forPurpose(
    MediaPurpose purpose,
    MediaQualityMode mode,
  ) => MediaImageProfile(
    edge: switch (purpose) {
      MediaPurpose.gallery => 1280,
      MediaPurpose.tackle => mode == MediaQualityMode.normal ? 1600 : 1280,
      _ => mode == MediaQualityMode.normal ? 2048 : 1600,
    },
    targetBytes: switch (purpose) {
      MediaPurpose.gallery => 400 * 1024,
      MediaPurpose.tackle => 500 * 1024,
      MediaPurpose.fish => 800 * 1024,
      MediaPurpose.waterbody => 900 * 1024,
    },
    initialQuality: mode == MediaQualityMode.normal ? 92 : 86,
    floorQuality: mode == MediaQualityMode.normal ? 84 : 80,
  );
}

class ProcessedMediaFile {
  const new({
    required this.path,
    required this.mime,
    required this.width,
    required this.height,
    required this.targetMet,
  });
  final String path;
  final String mime;
  final int width;
  final int height;
  final bool targetMet;
}

abstract interface class MediaProcessor {
  Future<({ProcessedMediaFile processed, ProcessedMediaFile thumbnail})>
  process(
    String inputPath,
    String outputDirectory,
    MediaPurpose purpose,
    MediaQualityMode mode,
  );
}

class AndroidMediaProcessor implements MediaProcessor {
  const new();
  static const channel = MethodChannel('com.fishtactix.app/media');
  @override
  Future<({ProcessedMediaFile processed, ProcessedMediaFile thumbnail})>
  process(
    String inputPath,
    String outputDirectory,
    MediaPurpose purpose,
    MediaQualityMode mode,
  ) async {
    final profile = MediaImageProfile.forPurpose(purpose, mode);
    final result = await channel.invokeMapMethod<String, Object?>('process', {
      'input': inputPath,
      'output_directory': outputDirectory,
      'edge': profile.edge,
      'target_bytes': profile.targetBytes,
      'initial_quality': profile.initialQuality,
      'floor_quality': profile.floorQuality,
    });
    ProcessedMediaFile file(String role) {
      final item = (result![role]! as Map).cast<String, Object?>();
      return ProcessedMediaFile(
        path: item['path']! as String,
        mime: item['mime']! as String,
        width: item['width']! as int,
        height: item['height']! as int,
        targetMet: item['target_met']! as bool,
      );
    }

    return (processed: file('processed'), thumbnail: file('thumbnail'));
  }
}
