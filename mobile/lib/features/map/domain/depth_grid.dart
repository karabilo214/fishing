import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:fishtactix/features/relief/domain/relief_map_view.dart';

/// One ~10 m cell of the fused nearshore depth grid (ADR-0062).
///
/// [maxM] is null when the bottom is not visible: the depth is deeper than
/// [minM]. Sources are not kept per cell; the user never sees them.
class DepthCell {
  const new({required this.minM, required this.maxM, required this.quality});

  final double minM;
  final double? maxM;

  /// Internal 1–100 score for choosing a casting square; never shown.
  final int quality;

  bool get deeperThan => maxM == null;
}

/// A tile of cells, row-major from its north-west corner.
class DepthGridTile {
  const new({
    required this.originLon,
    required this.originLat,
    required this.cellLon,
    required this.cellLat,
    required this.width,
    required this.height,
    required this.minCm,
    required this.maxCm,
    required this.quality,
  });

  factory fromJson(Map<String, Object?> json) {
    final width = (json['width']! as num).toInt();
    final height = (json['height']! as num).toInt();
    final minCm = _u16(json['depth_min_cm']! as String);
    final maxCm = _u16(json['depth_max_cm']! as String);
    final quality = Uint8List.fromList(
      zlib.decode(base64Decode(json['quality']! as String)),
    );
    final cells = width * height;
    if (minCm.length != cells ||
        maxCm.length != cells ||
        quality.length != cells) {
      throw const FormatException('Depth grid tile size mismatch');
    }
    return DepthGridTile(
      originLon: (json['origin_lon']! as num).toDouble(),
      originLat: (json['origin_lat']! as num).toDouble(),
      cellLon: (json['cell_lon']! as num).toDouble(),
      cellLat: (json['cell_lat']! as num).toDouble(),
      width: width,
      height: height,
      minCm: minCm,
      maxCm: maxCm,
      quality: quality,
    );
  }

  final double originLon;
  final double originLat;
  final double cellLon;
  final double cellLat;
  final int width;
  final int height;
  final Uint16List minCm;
  final Uint16List maxCm;
  final Uint8List quality;

  static Uint16List _u16(String encoded) {
    final bytes = Uint8List.fromList(zlib.decode(base64Decode(encoded)));
    if (bytes.length.isOdd) {
      throw const FormatException('Depth grid array has an odd length');
    }
    final data = ByteData.sublistView(bytes);
    final out = Uint16List(bytes.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = data.getUint16(i * 2, Endian.little);
    }
    return out;
  }

  DepthCell? cell(int row, int col) {
    if (row < 0 || col < 0 || row >= height || col >= width) {
      return null;
    }
    final i = row * width + col;
    final min = minCm[i];
    if (min == DepthGrid.noData) {
      return null;
    }
    final max = maxCm[i];
    return DepthCell(
      minM: min / 100,
      maxM: max == DepthGrid.deeperThanCode ? null : max / 100,
      quality: quality[i],
    );
  }

  DepthCell? at(double latitude, double longitude) {
    final col = ((longitude - originLon) / cellLon).floor();
    final row = ((originLat - latitude) / cellLat).floor();
    return cell(row, col);
  }
}

/// The fused nearshore depth grid of one waterbody, as served by
/// `GET /waterbodies/{id}/depth-grid`.
class DepthGrid {
  const new({
    required this.waterbodyId,
    required this.status,
    required this.tiles,
    this.attribution,
    this.latestImageDate,
    this.profileRelief,
    this.reliefCurrent = true,
    this.reliefPending = false,
  });

  factory fromJson(Map<String, Object?> json, {bool reliefPending = false}) =>
      DepthGrid(
        waterbodyId: json['waterbody_id']! as String,
        status: json['status']! as String,
        attribution: json['attribution'] as String?,
        latestImageDate: json['latest_image_date'] as String?,
        profileRelief: ReliefMapView.fromProfile(
          json['waterbody_id']! as String,
          json['profile_relief'],
        ),
        reliefCurrent: json['relief_current'] != false,
        reliefPending: reliefPending,
        tiles: [
          for (final tile in (json['tiles'] as List<Object?>? ?? const []))
            DepthGridTile.fromJson(tile! as Map<String, Object?>),
        ],
      );

  static const available = 'available';
  static const notComputed = 'not_computed';
  static const pending = 'pending';
  static const unavailable = 'unavailable';
  static const providerDisabled = 'provider_disabled';

  static const noData = 65535;
  static const deeperThanCode = 65534;

  final String waterbodyId;

  /// [available], [notComputed], [pending], [unavailable] or
  /// [providerDisabled] (grids are computed on demand on the server).
  final String status;
  final List<DepthGridTile> tiles;

  /// One general credit line for all sources (licences require it).
  final String? attribution;
  final String? latestImageDate;
  final ReliefMapView? profileRelief;
  final bool reliefCurrent;
  final bool reliefPending;

  bool get hasCells => status == available && tiles.isNotEmpty;

  /// Queued or being computed: worth asking again a little later.
  bool get isPending => status == pending || reliefPending;

  /// The cell under a point, or null where there is no depth.
  DepthCell? at(double latitude, double longitude) {
    for (final tile in tiles) {
      final cell = tile.at(latitude, longitude);
      if (cell != null) {
        return cell;
      }
    }
    return null;
  }

  /// Map layer data: runs of neighbouring cells of one depth class in a row
  /// are merged into one rectangle, so a lake strip stays a light GeoJSON.
  /// `depth_min_m` colours the layer like measured zones.
  Map<String, Object?> toGeoJson() {
    final features = <Map<String, Object?>>[];
    for (final tile in tiles) {
      for (var row = 0; row < tile.height; row++) {
        var col = 0;
        while (col < tile.width) {
          final cell = tile.cell(row, col);
          if (cell == null) {
            col++;
            continue;
          }
          final band = depthClass(cell);
          var end = col + 1;
          while (end < tile.width) {
            final next = tile.cell(row, end);
            if (next == null || depthClass(next) != band) {
              break;
            }
            end++;
          }
          final west = tile.originLon + col * tile.cellLon;
          final east = tile.originLon + end * tile.cellLon;
          final north = tile.originLat - row * tile.cellLat;
          final south = north - tile.cellLat;
          features.add({
            'type': 'Feature',
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [west, south],
                  [east, south],
                  [east, north],
                  [west, north],
                  [west, south],
                ],
              ],
            },
            'properties': {
              'depth_min_m': classLowerBound[band],
              'deeper_than': cell.deeperThan,
            },
          });
          col = end;
        }
      }
    }
    return {'type': 'FeatureCollection', 'features': features};
  }

  /// Display classes by the cell's lower bound, in metres.
  static const classLowerBound = [0.0, 1.0, 2.0, 3.0, 5.0, 10.0, 20.0];

  static int depthClass(DepthCell cell) {
    for (var i = classLowerBound.length - 1; i >= 0; i--) {
      if (cell.minM >= classLowerBound[i]) {
        return i;
      }
    }
    return 0;
  }
}
