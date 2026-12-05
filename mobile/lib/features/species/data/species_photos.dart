import 'dart:convert';

import 'package:flutter/services.dart';

class SpeciesPhoto {
  const new({
    required this.scientificName,
    required this.title,
    required this.asset,
    required this.credit,
    required this.source,
    required this.license,
    required this.licenseUrl,
    this.orientationAdjusted = false,
  });

  final String scientificName;
  final String title;
  final String asset;
  final String credit;
  final Uri source;
  final String license;
  final Uri licenseUrl;
  final bool orientationAdjusted;

  bool get requiresAttribution => license.startsWith('CC BY');
}

class SpeciesPhotos {
  static const manifestAsset = 'assets/legal/species_photos.json';
  static const _allowedLicenses = {
    'CC0 1.0': 'https://creativecommons.org/publicdomain/zero/1.0/',
    'Public domain': 'https://creativecommons.org/publicdomain/mark/1.0/',
    'CC BY 3.0': 'https://creativecommons.org/licenses/by/3.0/',
    'CC BY 4.0': 'https://creativecommons.org/licenses/by/4.0/',
    'CC BY-SA 3.0': 'https://creativecommons.org/licenses/by-sa/3.0/',
    'CC BY-SA 4.0': 'https://creativecommons.org/licenses/by-sa/4.0/',
  };
  static final _byBundle = Expando<Future<Map<String, SpeciesPhoto>>>();

  static Future<Map<String, SpeciesPhoto>> load(AssetBundle bundle) =>
      _byBundle[bundle] ??= _read(bundle);

  static Future<Map<String, SpeciesPhoto>> _read(AssetBundle bundle) async {
    final entries =
        jsonDecode(await bundle.loadString(manifestAsset)) as List<Object?>;
    final photos = <String, SpeciesPhoto>{};
    for (final entry in entries.cast<Map<String, Object?>>()) {
      final name = entry['scientific_name']! as String;
      final license = entry['license']! as String;
      final licenseUrl = Uri.parse(entry['license_url']! as String);
      if (_allowedLicenses[license] != '$licenseUrl') continue;
      photos[name] = SpeciesPhoto(
        scientificName: name,
        title: entry['title'] as String? ?? name,
        asset: 'assets/fish/species/${entry['file']}',
        credit: entry['credit']! as String,
        source: Uri.parse(entry['source']! as String),
        license: license,
        licenseUrl: licenseUrl,
        orientationAdjusted: entry['orientation_adjusted'] as bool? ?? false,
      );
    }
    return Map.unmodifiable(photos);
  }
}
