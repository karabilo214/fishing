/// A server change delivered by pull.
class SyncChange {
  const new({
    required this.entity,
    required this.id,
    required this.version,
    required this.deleted,
    required this.data,
  });

  factory fromJson(Map<String, Object?> json) => SyncChange(
    entity: json['entity']! as String,
    id: json['id']! as String,
    version: json['version']! as int,
    deleted: json['deleted']! as bool,
    data: json['data'] as Map<String, Object?>?,
  );

  final String entity;
  final String id;
  final int version;
  final bool deleted;
  final Map<String, Object?>? data;
}

enum PushStatus { applied, conflict, rejected }

/// Server result of one pushed operation.
class PushResult {
  const new({
    required this.opId,
    required this.status,
    this.code,
    this.version,
    this.record,
  });

  factory fromJson(Map<String, Object?> json) => PushResult(
    opId: json['op_id']! as String,
    status: PushStatus.values.byName(json['status']! as String),
    code: json['code'] as String?,
    version: json['version'] as int?,
    record: json['record'] as Map<String, Object?>?,
  );

  final String opId;
  final PushStatus status;
  final String? code;
  final int? version;
  final Map<String, Object?>? record;
}

class PullPage {
  const new({
    required this.changes,
    required this.cursor,
    required this.hasMore,
  });

  final List<SyncChange> changes;
  final String cursor;
  final bool hasMore;
}
