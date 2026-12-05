import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:fishtactix/features/map/domain/depth_area.dart';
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
    final originLon = (json['origin_lon']! as num).toDouble();
    final originLat = (json['origin_lat']! as num).toDouble();
    final cellLon = (json['cell_lon']! as num).toDouble();
    final cellLat = (json['cell_lat']! as num).toDouble();
    if (width < 1 ||
        width > 256 ||
        height < 1 ||
        height > 256 ||
        !originLon.isFinite ||
        !originLat.isFinite ||
        !cellLon.isFinite ||
        !cellLat.isFinite ||
        cellLon <= 0 ||
        cellLat <= 0) {
      throw const FormatException('Invalid depth grid geometry');
    }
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
      originLon: originLon,
      originLat: originLat,
      cellLon: cellLon,
      cellLat: cellLat,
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

  /// Reuses the original grid and masks cell centres outside the local circle.
  DepthGridTile? within(DepthArea area, DepthTileBounds bounds) {
    if (originLon >= bounds.east ||
        originLon + width * cellLon <= bounds.west ||
        originLat <= bounds.south ||
        originLat - height * cellLat >= bounds.north) {
      return null;
    }
    final lowRow = ((originLat - bounds.north) / cellLat).floor().clamp(
      0,
      height,
    );
    final highRow = ((originLat - bounds.south) / cellLat).ceil().clamp(
      0,
      height,
    );
    final lowCol = ((bounds.west - originLon) / cellLon).floor().clamp(
      0,
      width,
    );
    final highCol = ((bounds.east - originLon) / cellLon).ceil().clamp(
      0,
      width,
    );
    final clippedWidth = highCol - lowCol;
    final clippedHeight = highRow - lowRow;
    final length = clippedWidth * clippedHeight;
    if (length == 0) return null;

    final mins = Uint16List(length);
    final maxes = Uint16List(length);
    final scores = Uint8List(length);
    var hasData = false;
    for (var row = lowRow; row < highRow; row++) {
      final lat = originLat - (row + 0.5) * cellLat;
      for (var col = lowCol; col < highCol; col++) {
        final lon = originLon + (col + 0.5) * cellLon;
        final input = row * width + col;
        final output = (row - lowRow) * clippedWidth + col - lowCol;
        if (minCm[input] != DepthGrid.noData &&
            lat >= bounds.south &&
            lat < bounds.north &&
            lon >= bounds.west &&
            lon < bounds.east &&
            area.contains(lat, lon)) {
          mins[output] = minCm[input];
          maxes[output] = maxCm[input];
          scores[output] = quality[input];
          hasData = true;
        } else {
          mins[output] = DepthGrid.noData;
          maxes[output] = DepthGrid.noData;
        }
      }
    }
    return hasData
        ? DepthGridTile(
            originLon: originLon + lowCol * cellLon,
            originLat: originLat - lowRow * cellLat,
            cellLon: cellLon,
            cellLat: cellLat,
            width: clippedWidth,
            height: clippedHeight,
            minCm: mins,
            maxCm: maxes,
            quality: scores,
          )
        : null;
  }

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
    this.hasModelFallback = false,
    this.hasPendingTiles = false,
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
  final bool hasModelFallback;
  final bool hasPendingTiles;

  bool get hasCells => status == available && tiles.isNotEmpty;

  /// Queued or being computed: worth asking again a little later.
  bool get isPending => status == pending || reliefPending || hasPendingTiles;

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
