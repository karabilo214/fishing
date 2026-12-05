import 'package:fishtactix/core/units/depth_range.dart';
import 'package:flutter/foundation.dart';

enum TackleCategory { rods, reels, lines, lures, hooks, rigs, other }

/// User-entered equipment. Measurements are always stored in SI units.
@immutable
class TackleItem {
  new({
    required this.id,
    required this.ownerId,
    required Map<String, Object?> data,
  }) : data = Map.unmodifiable(_validated(data)) {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    );
    if (!uuid.hasMatch(id) || ownerId != 'guest' && !uuid.hasMatch(ownerId)) {
      throw const FormatException('Invalid tackle identity.');
    }
  }
  factory fromJson(Map<String, Object?> json) => TackleItem(
    id: json['id']! as String,
    ownerId: json['owner_id']! as String,
    data: Map.of(json)
      ..remove('id')
      ..remove('owner_id'),
  );
  final String id;
  final String ownerId;
  final Map<String, Object?> data;
  String get name => data['name']! as String;
  TackleCategory get category =>
      TackleCategory.values.byName(data['category']! as String);
  int get quantity => data['quantity']! as int;
  bool get available => data['available']! as bool;
  bool get archived => data['archived']! as bool;
  bool get eligible => quantity > 0 && available && !archived;
  DepthRange? get workingDepth => readDepthRange(data['working_depth_m']);
  List<String> get photoIds =>
      List.unmodifiable((data['photo_ids']! as List).cast<String>());
  DateTime get updatedAt => DateTime.parse(data['updated_at']! as String);
  Map<String, Object?> toJson() => {'id': id, 'owner_id': ownerId, ...data};
  Map<String, Object?> toWire() => Map.of(data);
  TackleItem change(Map<String, Object?> changes) =>
      TackleItem(id: id, ownerId: ownerId, data: {...data, ...changes});
  static const optionalText = [
    'type',
    'color',
    'size',
    'material',
    'manufacturer',
    'model',
    'notes',
  ];
  static Map<String, Object?> _validated(Map<String, Object?> input) {
    final category = input['category'];
    final name = input['name'];
    if (category is! String ||
        !TackleCategory.values.any((value) => value.name == category) ||
        name is! String ||
        name.trim().isEmpty) {
      throw const FormatException('Invalid tackle fields.');
    }
    final quantity = input['quantity'] ?? 1;
    if (quantity is! int || quantity < 0) {
      throw const FormatException('Invalid quantity.');
    }
    for (final key in optionalText) {
      if (input[key] != null && input[key] is! String) {
        throw const FormatException('Invalid tackle text.');
      }
    }
    for (final key in ['length_m', 'weight_kg']) {
      final value = input[key];
      if (value != null && (value is! num || !value.isFinite || value < 0)) {
        throw const FormatException('Invalid tackle measurement.');
      }
    }
    final range = readDepthRange(input['working_depth_m']);
    if (input['working_depth_m'] != null && range == null) {
      throw const FormatException('Invalid tackle working depth.');
    }
    final photos = input['photo_ids'] ?? <String>[];
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    );
    if (photos is! List ||
        photos.any((value) => value is! String || !uuid.hasMatch(value)) ||
        photos.toSet().length != photos.length) {
      throw const FormatException('Invalid tackle photos.');
    }
    for (final key in ['available', 'archived']) {
      if (input[key] != null && input[key] is! bool) {
        throw const FormatException('Invalid tackle state.');
      }
    }
    for (final key in ['created_at', 'updated_at']) {
      final value = input[key];
      if (value is! String || DateTime.tryParse(value)?.isUtc != true) {
        throw const FormatException('Invalid tackle timestamp.');
      }
    }
    return {
      'category': category,
      'name': name.trim(),
      for (final key in optionalText) key: input[key],
      'length_m': input['length_m'],
      'weight_kg': input['weight_kg'],
      'working_depth_m': range == null
          ? null
          : Map<String, double>.unmodifiable(depthRangeJson(range)),
      'quantity': quantity,
      'available': input['available'] ?? true,
      'archived': input['archived'] ?? false,
      'photo_ids': List<String>.unmodifiable(photos.cast<String>()),
      'created_at': input['created_at'],
      'updated_at': input['updated_at'],
    };
  }
}
