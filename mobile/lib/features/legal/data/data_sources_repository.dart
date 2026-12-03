import 'package:fishtactix/features/legal/domain/data_sources.dart';
import 'package:flutter/services.dart';

/// Loads only the application asset; opening the notices makes no HTTP calls.
class DataSourcesRepository {
  const new(this.bundle);

  static const assetPath = 'assets/legal/data_sources.json';
  final AssetBundle bundle;

  Future<DataSources> load() async =>
      DataSources.fromJson(await bundle.loadString(assetPath));
}
