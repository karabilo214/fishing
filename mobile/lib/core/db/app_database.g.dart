// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ReliefSnapshotCachesTable extends ReliefSnapshotCaches
    with TableInfo<$ReliefSnapshotCachesTable, ReliefSnapshotCache> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReliefSnapshotCachesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _waterbodyIdMeta = const VerificationMeta(
    'waterbodyId',
  );
  @override
  late final GeneratedColumn<String> waterbodyId = GeneratedColumn<String>(
    'waterbody_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _datasetIdMeta = const VerificationMeta(
    'datasetId',
  );
  @override
  late final GeneratedColumn<String> datasetId = GeneratedColumn<String>(
    'dataset_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scopeKeyMeta = const VerificationMeta(
    'scopeKey',
  );
  @override
  late final GeneratedColumn<String> scopeKey = GeneratedColumn<String>(
    'scope_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('waterbody'),
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadSha256Meta = const VerificationMeta(
    'payloadSha256',
  );
  @override
  late final GeneratedColumn<String> payloadSha256 = GeneratedColumn<String>(
    'payload_sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    waterbodyId,
    datasetId,
    scopeKey,
    payload,
    payloadSha256,
    checkedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'relief_snapshot_caches';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReliefSnapshotCache> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('waterbody_id')) {
      context.handle(
        _waterbodyIdMeta,
        waterbodyId.isAcceptableOrUnknown(
          data['waterbody_id']!,
          _waterbodyIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_waterbodyIdMeta);
    }
    if (data.containsKey('dataset_id')) {
      context.handle(
        _datasetIdMeta,
        datasetId.isAcceptableOrUnknown(data['dataset_id']!, _datasetIdMeta),
      );
    } else if (isInserting) {
      context.missing(_datasetIdMeta);
    }
    if (data.containsKey('scope_key')) {
      context.handle(
        _scopeKeyMeta,
        scopeKey.isAcceptableOrUnknown(data['scope_key']!, _scopeKeyMeta),
      );
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('payload_sha256')) {
      context.handle(
        _payloadSha256Meta,
        payloadSha256.isAcceptableOrUnknown(
          data['payload_sha256']!,
          _payloadSha256Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadSha256Meta);
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {waterbodyId, datasetId, scopeKey};
  @override
  ReliefSnapshotCache map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReliefSnapshotCache(
      waterbodyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}waterbody_id'],
      )!,
      datasetId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dataset_id'],
      )!,
      scopeKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope_key'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      payloadSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_sha256'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $ReliefSnapshotCachesTable createAlias(String alias) {
    return $ReliefSnapshotCachesTable(attachedDatabase, alias);
  }
}

class ReliefSnapshotCache extends DataClass
    implements Insertable<ReliefSnapshotCache> {
  final String waterbodyId;
  final String datasetId;
  final String scopeKey;
  final String payload;
  final String payloadSha256;
  final DateTime checkedAt;
  const ReliefSnapshotCache({
    required this.waterbodyId,
    required this.datasetId,
    required this.scopeKey,
    required this.payload,
    required this.payloadSha256,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['waterbody_id'] = Variable<String>(waterbodyId);
    map['dataset_id'] = Variable<String>(datasetId);
    map['scope_key'] = Variable<String>(scopeKey);
    map['payload'] = Variable<String>(payload);
    map['payload_sha256'] = Variable<String>(payloadSha256);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  ReliefSnapshotCachesCompanion toCompanion(bool nullToAbsent) {
    return ReliefSnapshotCachesCompanion(
      waterbodyId: Value(waterbodyId),
      datasetId: Value(datasetId),
      scopeKey: Value(scopeKey),
      payload: Value(payload),
      payloadSha256: Value(payloadSha256),
      checkedAt: Value(checkedAt),
    );
  }

  factory ReliefSnapshotCache.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReliefSnapshotCache(
      waterbodyId: serializer.fromJson<String>(json['waterbodyId']),
      datasetId: serializer.fromJson<String>(json['datasetId']),
      scopeKey: serializer.fromJson<String>(json['scopeKey']),
      payload: serializer.fromJson<String>(json['payload']),
      payloadSha256: serializer.fromJson<String>(json['payloadSha256']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'waterbodyId': serializer.toJson<String>(waterbodyId),
      'datasetId': serializer.toJson<String>(datasetId),
      'scopeKey': serializer.toJson<String>(scopeKey),
      'payload': serializer.toJson<String>(payload),
      'payloadSha256': serializer.toJson<String>(payloadSha256),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  ReliefSnapshotCache copyWith({
    String? waterbodyId,
    String? datasetId,
    String? scopeKey,
    String? payload,
    String? payloadSha256,
    DateTime? checkedAt,
  }) => ReliefSnapshotCache(
    waterbodyId: waterbodyId ?? this.waterbodyId,
    datasetId: datasetId ?? this.datasetId,
    scopeKey: scopeKey ?? this.scopeKey,
    payload: payload ?? this.payload,
    payloadSha256: payloadSha256 ?? this.payloadSha256,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  ReliefSnapshotCache copyWithCompanion(ReliefSnapshotCachesCompanion data) {
    return ReliefSnapshotCache(
      waterbodyId: data.waterbodyId.present
          ? data.waterbodyId.value
          : this.waterbodyId,
      datasetId: data.datasetId.present ? data.datasetId.value : this.datasetId,
      scopeKey: data.scopeKey.present ? data.scopeKey.value : this.scopeKey,
      payload: data.payload.present ? data.payload.value : this.payload,
      payloadSha256: data.payloadSha256.present
          ? data.payloadSha256.value
          : this.payloadSha256,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReliefSnapshotCache(')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('datasetId: $datasetId, ')
          ..write('scopeKey: $scopeKey, ')
          ..write('payload: $payload, ')
          ..write('payloadSha256: $payloadSha256, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    waterbodyId,
    datasetId,
    scopeKey,
    payload,
    payloadSha256,
    checkedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReliefSnapshotCache &&
          other.waterbodyId == this.waterbodyId &&
          other.datasetId == this.datasetId &&
          other.scopeKey == this.scopeKey &&
          other.payload == this.payload &&
          other.payloadSha256 == this.payloadSha256 &&
          other.checkedAt == this.checkedAt);
}

class ReliefSnapshotCachesCompanion
    extends UpdateCompanion<ReliefSnapshotCache> {
  final Value<String> waterbodyId;
  final Value<String> datasetId;
  final Value<String> scopeKey;
  final Value<String> payload;
  final Value<String> payloadSha256;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const ReliefSnapshotCachesCompanion({
    this.waterbodyId = const Value.absent(),
    this.datasetId = const Value.absent(),
    this.scopeKey = const Value.absent(),
    this.payload = const Value.absent(),
    this.payloadSha256 = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReliefSnapshotCachesCompanion.insert({
    required String waterbodyId,
    required String datasetId,
    this.scopeKey = const Value.absent(),
    required String payload,
    required String payloadSha256,
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : waterbodyId = Value(waterbodyId),
       datasetId = Value(datasetId),
       payload = Value(payload),
       payloadSha256 = Value(payloadSha256),
       checkedAt = Value(checkedAt);
  static Insertable<ReliefSnapshotCache> custom({
    Expression<String>? waterbodyId,
    Expression<String>? datasetId,
    Expression<String>? scopeKey,
    Expression<String>? payload,
    Expression<String>? payloadSha256,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (waterbodyId != null) 'waterbody_id': waterbodyId,
      if (datasetId != null) 'dataset_id': datasetId,
      if (scopeKey != null) 'scope_key': scopeKey,
      if (payload != null) 'payload': payload,
      if (payloadSha256 != null) 'payload_sha256': payloadSha256,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReliefSnapshotCachesCompanion copyWith({
    Value<String>? waterbodyId,
    Value<String>? datasetId,
    Value<String>? scopeKey,
    Value<String>? payload,
    Value<String>? payloadSha256,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return ReliefSnapshotCachesCompanion(
      waterbodyId: waterbodyId ?? this.waterbodyId,
      datasetId: datasetId ?? this.datasetId,
      scopeKey: scopeKey ?? this.scopeKey,
      payload: payload ?? this.payload,
      payloadSha256: payloadSha256 ?? this.payloadSha256,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (waterbodyId.present) {
      map['waterbody_id'] = Variable<String>(waterbodyId.value);
    }
    if (datasetId.present) {
      map['dataset_id'] = Variable<String>(datasetId.value);
    }
    if (scopeKey.present) {
      map['scope_key'] = Variable<String>(scopeKey.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (payloadSha256.present) {
      map['payload_sha256'] = Variable<String>(payloadSha256.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReliefSnapshotCachesCompanion(')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('datasetId: $datasetId, ')
          ..write('scopeKey: $scopeKey, ')
          ..write('payload: $payload, ')
          ..write('payloadSha256: $payloadSha256, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RecommendationFeedbackTable extends RecommendationFeedback
    with TableInfo<$RecommendationFeedbackTable, RecommendationFeedbackRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecommendationFeedbackTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _responseMeta = const VerificationMeta(
    'response',
  );
  @override
  late final GeneratedColumn<String> response = GeneratedColumn<String>(
    'response',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pendingResponseMeta = const VerificationMeta(
    'pendingResponse',
  );
  @override
  late final GeneratedColumn<String> pendingResponse = GeneratedColumn<String>(
    'pending_response',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _conflictMeta = const VerificationMeta(
    'conflict',
  );
  @override
  late final GeneratedColumn<bool> conflict = GeneratedColumn<bool>(
    'conflict',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("conflict" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    id,
    response,
    pendingResponse,
    version,
    conflict,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recommendation_feedback';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecommendationFeedbackRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('response')) {
      context.handle(
        _responseMeta,
        response.isAcceptableOrUnknown(data['response']!, _responseMeta),
      );
    }
    if (data.containsKey('pending_response')) {
      context.handle(
        _pendingResponseMeta,
        pendingResponse.isAcceptableOrUnknown(
          data['pending_response']!,
          _pendingResponseMeta,
        ),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('conflict')) {
      context.handle(
        _conflictMeta,
        conflict.isAcceptableOrUnknown(data['conflict']!, _conflictMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  RecommendationFeedbackRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecommendationFeedbackRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      response: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}response'],
      ),
      pendingResponse: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pending_response'],
      ),
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      ),
      conflict: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}conflict'],
      )!,
    );
  }

  @override
  $RecommendationFeedbackTable createAlias(String alias) {
    return $RecommendationFeedbackTable(attachedDatabase, alias);
  }
}

class RecommendationFeedbackRow extends DataClass
    implements Insertable<RecommendationFeedbackRow> {
  final String ownerId;
  final String id;
  final String? response;
  final String? pendingResponse;
  final int? version;
  final bool conflict;
  const RecommendationFeedbackRow({
    required this.ownerId,
    required this.id,
    this.response,
    this.pendingResponse,
    this.version,
    required this.conflict,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || response != null) {
      map['response'] = Variable<String>(response);
    }
    if (!nullToAbsent || pendingResponse != null) {
      map['pending_response'] = Variable<String>(pendingResponse);
    }
    if (!nullToAbsent || version != null) {
      map['version'] = Variable<int>(version);
    }
    map['conflict'] = Variable<bool>(conflict);
    return map;
  }

  RecommendationFeedbackCompanion toCompanion(bool nullToAbsent) {
    return RecommendationFeedbackCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      response: response == null && nullToAbsent
          ? const Value.absent()
          : Value(response),
      pendingResponse: pendingResponse == null && nullToAbsent
          ? const Value.absent()
          : Value(pendingResponse),
      version: version == null && nullToAbsent
          ? const Value.absent()
          : Value(version),
      conflict: Value(conflict),
    );
  }

  factory RecommendationFeedbackRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecommendationFeedbackRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      response: serializer.fromJson<String?>(json['response']),
      pendingResponse: serializer.fromJson<String?>(json['pendingResponse']),
      version: serializer.fromJson<int?>(json['version']),
      conflict: serializer.fromJson<bool>(json['conflict']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'response': serializer.toJson<String?>(response),
      'pendingResponse': serializer.toJson<String?>(pendingResponse),
      'version': serializer.toJson<int?>(version),
      'conflict': serializer.toJson<bool>(conflict),
    };
  }

  RecommendationFeedbackRow copyWith({
    String? ownerId,
    String? id,
    Value<String?> response = const Value.absent(),
    Value<String?> pendingResponse = const Value.absent(),
    Value<int?> version = const Value.absent(),
    bool? conflict,
  }) => RecommendationFeedbackRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    response: response.present ? response.value : this.response,
    pendingResponse: pendingResponse.present
        ? pendingResponse.value
        : this.pendingResponse,
    version: version.present ? version.value : this.version,
    conflict: conflict ?? this.conflict,
  );
  RecommendationFeedbackRow copyWithCompanion(
    RecommendationFeedbackCompanion data,
  ) {
    return RecommendationFeedbackRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      response: data.response.present ? data.response.value : this.response,
      pendingResponse: data.pendingResponse.present
          ? data.pendingResponse.value
          : this.pendingResponse,
      version: data.version.present ? data.version.value : this.version,
      conflict: data.conflict.present ? data.conflict.value : this.conflict,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecommendationFeedbackRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('response: $response, ')
          ..write('pendingResponse: $pendingResponse, ')
          ..write('version: $version, ')
          ..write('conflict: $conflict')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerId, id, response, pendingResponse, version, conflict);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecommendationFeedbackRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.response == this.response &&
          other.pendingResponse == this.pendingResponse &&
          other.version == this.version &&
          other.conflict == this.conflict);
}

class RecommendationFeedbackCompanion
    extends UpdateCompanion<RecommendationFeedbackRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String?> response;
  final Value<String?> pendingResponse;
  final Value<int?> version;
  final Value<bool> conflict;
  final Value<int> rowid;
  const RecommendationFeedbackCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.response = const Value.absent(),
    this.pendingResponse = const Value.absent(),
    this.version = const Value.absent(),
    this.conflict = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecommendationFeedbackCompanion.insert({
    required String ownerId,
    required String id,
    this.response = const Value.absent(),
    this.pendingResponse = const Value.absent(),
    this.version = const Value.absent(),
    this.conflict = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id);
  static Insertable<RecommendationFeedbackRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? response,
    Expression<String>? pendingResponse,
    Expression<int>? version,
    Expression<bool>? conflict,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (response != null) 'response': response,
      if (pendingResponse != null) 'pending_response': pendingResponse,
      if (version != null) 'version': version,
      if (conflict != null) 'conflict': conflict,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecommendationFeedbackCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String?>? response,
    Value<String?>? pendingResponse,
    Value<int?>? version,
    Value<bool>? conflict,
    Value<int>? rowid,
  }) {
    return RecommendationFeedbackCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      response: response ?? this.response,
      pendingResponse: pendingResponse ?? this.pendingResponse,
      version: version ?? this.version,
      conflict: conflict ?? this.conflict,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (response.present) {
      map['response'] = Variable<String>(response.value);
    }
    if (pendingResponse.present) {
      map['pending_response'] = Variable<String>(pendingResponse.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (conflict.present) {
      map['conflict'] = Variable<bool>(conflict.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecommendationFeedbackCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('response: $response, ')
          ..write('pendingResponse: $pendingResponse, ')
          ..write('version: $version, ')
          ..write('conflict: $conflict, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncStateTable extends SyncState
    with TableInfo<$SyncStateTable, SyncStateData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncStateData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  SyncStateData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncStateData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $SyncStateTable createAlias(String alias) {
    return $SyncStateTable(attachedDatabase, alias);
  }
}

class SyncStateData extends DataClass implements Insertable<SyncStateData> {
  final String key;
  final String value;
  const SyncStateData({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  SyncStateCompanion toCompanion(bool nullToAbsent) {
    return SyncStateCompanion(key: Value(key), value: Value(value));
  }

  factory SyncStateData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncStateData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  SyncStateData copyWith({String? key, String? value}) =>
      SyncStateData(key: key ?? this.key, value: value ?? this.value);
  SyncStateData copyWithCompanion(SyncStateCompanion data) {
    return SyncStateData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateData(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncStateData &&
          other.key == this.key &&
          other.value == this.value);
}

class SyncStateCompanion extends UpdateCompanion<SyncStateData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const SyncStateCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncStateCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<SyncStateData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncStateCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return SyncStateCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxTable extends Outbox with TableInfo<$OutboxTable, OutboxData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _opIdMeta = const VerificationMeta('opId');
  @override
  late final GeneratedColumn<String> opId = GeneratedColumn<String>(
    'op_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
    'entity',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordIdMeta = const VerificationMeta(
    'recordId',
  );
  @override
  late final GeneratedColumn<String> recordId = GeneratedColumn<String>(
    'record_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baseVersionMeta = const VerificationMeta(
    'baseVersion',
  );
  @override
  late final GeneratedColumn<int> baseVersion = GeneratedColumn<int>(
    'base_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dataMeta = const VerificationMeta('data');
  @override
  late final GeneratedColumn<String> data = GeneratedColumn<String>(
    'data',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<OutboxStatus, String> status =
      GeneratedColumn<String>(
        'status',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<OutboxStatus>($OutboxTable.$converterstatus);
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _nextAttemptAtMeta = const VerificationMeta(
    'nextAttemptAt',
  );
  @override
  late final GeneratedColumn<DateTime> nextAttemptAt =
      GeneratedColumn<DateTime>(
        'next_attempt_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    opId,
    entity,
    recordId,
    action,
    baseVersion,
    data,
    status,
    attempts,
    nextAttemptAt,
    lastError,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('op_id')) {
      context.handle(
        _opIdMeta,
        opId.isAcceptableOrUnknown(data['op_id']!, _opIdMeta),
      );
    } else if (isInserting) {
      context.missing(_opIdMeta);
    }
    if (data.containsKey('entity')) {
      context.handle(
        _entityMeta,
        entity.isAcceptableOrUnknown(data['entity']!, _entityMeta),
      );
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('record_id')) {
      context.handle(
        _recordIdMeta,
        recordId.isAcceptableOrUnknown(data['record_id']!, _recordIdMeta),
      );
    } else if (isInserting) {
      context.missing(_recordIdMeta);
    }
    if (data.containsKey('action')) {
      context.handle(
        _actionMeta,
        action.isAcceptableOrUnknown(data['action']!, _actionMeta),
      );
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('base_version')) {
      context.handle(
        _baseVersionMeta,
        baseVersion.isAcceptableOrUnknown(
          data['base_version']!,
          _baseVersionMeta,
        ),
      );
    }
    if (data.containsKey('data')) {
      context.handle(
        _dataMeta,
        this.data.isAcceptableOrUnknown(data['data']!, _dataMeta),
      );
    } else if (isInserting) {
      context.missing(_dataMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('next_attempt_at')) {
      context.handle(
        _nextAttemptAtMeta,
        nextAttemptAt.isAcceptableOrUnknown(
          data['next_attempt_at']!,
          _nextAttemptAtMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OutboxData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      opId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}op_id'],
      )!,
      entity: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity'],
      )!,
      recordId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_id'],
      )!,
      action: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action'],
      )!,
      baseVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}base_version'],
      ),
      data: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data'],
      )!,
      status: $OutboxTable.$converterstatus.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}status'],
        )!,
      ),
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      nextAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}next_attempt_at'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $OutboxTable createAlias(String alias) {
    return $OutboxTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<OutboxStatus, String, String> $converterstatus =
      const EnumNameConverter<OutboxStatus>(OutboxStatus.values);
}

class OutboxData extends DataClass implements Insertable<OutboxData> {
  final int id;

  /// Generated once when queued; re-sending the same op is safe on the server.
  final String opId;
  final String entity;
  final String recordId;
  final String action;
  final int? baseVersion;

  /// JSON object with the changed fields.
  final String data;
  final OutboxStatus status;
  final int attempts;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;
  const OutboxData({
    required this.id,
    required this.opId,
    required this.entity,
    required this.recordId,
    required this.action,
    this.baseVersion,
    required this.data,
    required this.status,
    required this.attempts,
    this.nextAttemptAt,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['op_id'] = Variable<String>(opId);
    map['entity'] = Variable<String>(entity);
    map['record_id'] = Variable<String>(recordId);
    map['action'] = Variable<String>(action);
    if (!nullToAbsent || baseVersion != null) {
      map['base_version'] = Variable<int>(baseVersion);
    }
    map['data'] = Variable<String>(data);
    {
      map['status'] = Variable<String>(
        $OutboxTable.$converterstatus.toSql(status),
      );
    }
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || nextAttemptAt != null) {
      map['next_attempt_at'] = Variable<DateTime>(nextAttemptAt);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  OutboxCompanion toCompanion(bool nullToAbsent) {
    return OutboxCompanion(
      id: Value(id),
      opId: Value(opId),
      entity: Value(entity),
      recordId: Value(recordId),
      action: Value(action),
      baseVersion: baseVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(baseVersion),
      data: Value(data),
      status: Value(status),
      attempts: Value(attempts),
      nextAttemptAt: nextAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextAttemptAt),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory OutboxData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxData(
      id: serializer.fromJson<int>(json['id']),
      opId: serializer.fromJson<String>(json['opId']),
      entity: serializer.fromJson<String>(json['entity']),
      recordId: serializer.fromJson<String>(json['recordId']),
      action: serializer.fromJson<String>(json['action']),
      baseVersion: serializer.fromJson<int?>(json['baseVersion']),
      data: serializer.fromJson<String>(json['data']),
      status: $OutboxTable.$converterstatus.fromJson(
        serializer.fromJson<String>(json['status']),
      ),
      attempts: serializer.fromJson<int>(json['attempts']),
      nextAttemptAt: serializer.fromJson<DateTime?>(json['nextAttemptAt']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'opId': serializer.toJson<String>(opId),
      'entity': serializer.toJson<String>(entity),
      'recordId': serializer.toJson<String>(recordId),
      'action': serializer.toJson<String>(action),
      'baseVersion': serializer.toJson<int?>(baseVersion),
      'data': serializer.toJson<String>(data),
      'status': serializer.toJson<String>(
        $OutboxTable.$converterstatus.toJson(status),
      ),
      'attempts': serializer.toJson<int>(attempts),
      'nextAttemptAt': serializer.toJson<DateTime?>(nextAttemptAt),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  OutboxData copyWith({
    int? id,
    String? opId,
    String? entity,
    String? recordId,
    String? action,
    Value<int?> baseVersion = const Value.absent(),
    String? data,
    OutboxStatus? status,
    int? attempts,
    Value<DateTime?> nextAttemptAt = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => OutboxData(
    id: id ?? this.id,
    opId: opId ?? this.opId,
    entity: entity ?? this.entity,
    recordId: recordId ?? this.recordId,
    action: action ?? this.action,
    baseVersion: baseVersion.present ? baseVersion.value : this.baseVersion,
    data: data ?? this.data,
    status: status ?? this.status,
    attempts: attempts ?? this.attempts,
    nextAttemptAt: nextAttemptAt.present
        ? nextAttemptAt.value
        : this.nextAttemptAt,
    lastError: lastError.present ? lastError.value : this.lastError,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  OutboxData copyWithCompanion(OutboxCompanion data) {
    return OutboxData(
      id: data.id.present ? data.id.value : this.id,
      opId: data.opId.present ? data.opId.value : this.opId,
      entity: data.entity.present ? data.entity.value : this.entity,
      recordId: data.recordId.present ? data.recordId.value : this.recordId,
      action: data.action.present ? data.action.value : this.action,
      baseVersion: data.baseVersion.present
          ? data.baseVersion.value
          : this.baseVersion,
      data: data.data.present ? data.data.value : this.data,
      status: data.status.present ? data.status.value : this.status,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      nextAttemptAt: data.nextAttemptAt.present
          ? data.nextAttemptAt.value
          : this.nextAttemptAt,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxData(')
          ..write('id: $id, ')
          ..write('opId: $opId, ')
          ..write('entity: $entity, ')
          ..write('recordId: $recordId, ')
          ..write('action: $action, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('data: $data, ')
          ..write('status: $status, ')
          ..write('attempts: $attempts, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    opId,
    entity,
    recordId,
    action,
    baseVersion,
    data,
    status,
    attempts,
    nextAttemptAt,
    lastError,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxData &&
          other.id == this.id &&
          other.opId == this.opId &&
          other.entity == this.entity &&
          other.recordId == this.recordId &&
          other.action == this.action &&
          other.baseVersion == this.baseVersion &&
          other.data == this.data &&
          other.status == this.status &&
          other.attempts == this.attempts &&
          other.nextAttemptAt == this.nextAttemptAt &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class OutboxCompanion extends UpdateCompanion<OutboxData> {
  final Value<int> id;
  final Value<String> opId;
  final Value<String> entity;
  final Value<String> recordId;
  final Value<String> action;
  final Value<int?> baseVersion;
  final Value<String> data;
  final Value<OutboxStatus> status;
  final Value<int> attempts;
  final Value<DateTime?> nextAttemptAt;
  final Value<String?> lastError;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  const OutboxCompanion({
    this.id = const Value.absent(),
    this.opId = const Value.absent(),
    this.entity = const Value.absent(),
    this.recordId = const Value.absent(),
    this.action = const Value.absent(),
    this.baseVersion = const Value.absent(),
    this.data = const Value.absent(),
    this.status = const Value.absent(),
    this.attempts = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  OutboxCompanion.insert({
    this.id = const Value.absent(),
    required String opId,
    required String entity,
    required String recordId,
    required String action,
    this.baseVersion = const Value.absent(),
    required String data,
    required OutboxStatus status,
    this.attempts = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.lastError = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : opId = Value(opId),
       entity = Value(entity),
       recordId = Value(recordId),
       action = Value(action),
       data = Value(data),
       status = Value(status),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<OutboxData> custom({
    Expression<int>? id,
    Expression<String>? opId,
    Expression<String>? entity,
    Expression<String>? recordId,
    Expression<String>? action,
    Expression<int>? baseVersion,
    Expression<String>? data,
    Expression<String>? status,
    Expression<int>? attempts,
    Expression<DateTime>? nextAttemptAt,
    Expression<String>? lastError,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (opId != null) 'op_id': opId,
      if (entity != null) 'entity': entity,
      if (recordId != null) 'record_id': recordId,
      if (action != null) 'action': action,
      if (baseVersion != null) 'base_version': baseVersion,
      if (data != null) 'data': data,
      if (status != null) 'status': status,
      if (attempts != null) 'attempts': attempts,
      if (nextAttemptAt != null) 'next_attempt_at': nextAttemptAt,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  OutboxCompanion copyWith({
    Value<int>? id,
    Value<String>? opId,
    Value<String>? entity,
    Value<String>? recordId,
    Value<String>? action,
    Value<int?>? baseVersion,
    Value<String>? data,
    Value<OutboxStatus>? status,
    Value<int>? attempts,
    Value<DateTime?>? nextAttemptAt,
    Value<String?>? lastError,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
  }) {
    return OutboxCompanion(
      id: id ?? this.id,
      opId: opId ?? this.opId,
      entity: entity ?? this.entity,
      recordId: recordId ?? this.recordId,
      action: action ?? this.action,
      baseVersion: baseVersion ?? this.baseVersion,
      data: data ?? this.data,
      status: status ?? this.status,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (opId.present) {
      map['op_id'] = Variable<String>(opId.value);
    }
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (recordId.present) {
      map['record_id'] = Variable<String>(recordId.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (baseVersion.present) {
      map['base_version'] = Variable<int>(baseVersion.value);
    }
    if (data.present) {
      map['data'] = Variable<String>(data.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(
        $OutboxTable.$converterstatus.toSql(status.value),
      );
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (nextAttemptAt.present) {
      map['next_attempt_at'] = Variable<DateTime>(nextAttemptAt.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxCompanion(')
          ..write('id: $id, ')
          ..write('opId: $opId, ')
          ..write('entity: $entity, ')
          ..write('recordId: $recordId, ')
          ..write('action: $action, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('data: $data, ')
          ..write('status: $status, ')
          ..write('attempts: $attempts, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $ProfilesTable extends Profiles with TableInfo<$ProfilesTable, Profile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publicIdMeta = const VerificationMeta(
    'publicId',
  );
  @override
  late final GeneratedColumn<String> publicId = GeneratedColumn<String>(
    'public_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nicknameMeta = const VerificationMeta(
    'nickname',
  );
  @override
  late final GeneratedColumn<String> nickname = GeneratedColumn<String>(
    'nickname',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _countryCodeMeta = const VerificationMeta(
    'countryCode',
  );
  @override
  late final GeneratedColumn<String> countryCode = GeneratedColumn<String>(
    'country_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _experienceMeta = const VerificationMeta(
    'experience',
  );
  @override
  late final GeneratedColumn<String> experience = GeneratedColumn<String>(
    'experience',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fishingFromMeta = const VerificationMeta(
    'fishingFrom',
  );
  @override
  late final GeneratedColumn<String> fishingFrom = GeneratedColumn<String>(
    'fishing_from',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fishingMethodsMeta = const VerificationMeta(
    'fishingMethods',
  );
  @override
  late final GeneratedColumn<String> fishingMethods = GeneratedColumn<String>(
    'fishing_methods',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    userId,
    publicId,
    nickname,
    countryCode,
    experience,
    fishingFrom,
    fishingMethods,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'profiles';
  @override
  VerificationContext validateIntegrity(
    Insertable<Profile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('public_id')) {
      context.handle(
        _publicIdMeta,
        publicId.isAcceptableOrUnknown(data['public_id']!, _publicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_publicIdMeta);
    }
    if (data.containsKey('nickname')) {
      context.handle(
        _nicknameMeta,
        nickname.isAcceptableOrUnknown(data['nickname']!, _nicknameMeta),
      );
    }
    if (data.containsKey('country_code')) {
      context.handle(
        _countryCodeMeta,
        countryCode.isAcceptableOrUnknown(
          data['country_code']!,
          _countryCodeMeta,
        ),
      );
    }
    if (data.containsKey('experience')) {
      context.handle(
        _experienceMeta,
        experience.isAcceptableOrUnknown(data['experience']!, _experienceMeta),
      );
    }
    if (data.containsKey('fishing_from')) {
      context.handle(
        _fishingFromMeta,
        fishingFrom.isAcceptableOrUnknown(
          data['fishing_from']!,
          _fishingFromMeta,
        ),
      );
    }
    if (data.containsKey('fishing_methods')) {
      context.handle(
        _fishingMethodsMeta,
        fishingMethods.isAcceptableOrUnknown(
          data['fishing_methods']!,
          _fishingMethodsMeta,
        ),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId};
  @override
  Profile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Profile(
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      publicId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_id'],
      )!,
      nickname: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}nickname'],
      ),
      countryCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}country_code'],
      ),
      experience: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}experience'],
      ),
      fishingFrom: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fishing_from'],
      ),
      fishingMethods: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fishing_methods'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $ProfilesTable createAlias(String alias) {
    return $ProfilesTable(attachedDatabase, alias);
  }
}

class Profile extends DataClass implements Insertable<Profile> {
  final String userId;
  final String publicId;
  final String? nickname;
  final String? countryCode;
  final String? experience;
  final String? fishingFrom;

  /// JSON array of method codes.
  final String fishingMethods;

  /// Server version this copy is based on.
  final int version;
  const Profile({
    required this.userId,
    required this.publicId,
    this.nickname,
    this.countryCode,
    this.experience,
    this.fishingFrom,
    required this.fishingMethods,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['public_id'] = Variable<String>(publicId);
    if (!nullToAbsent || nickname != null) {
      map['nickname'] = Variable<String>(nickname);
    }
    if (!nullToAbsent || countryCode != null) {
      map['country_code'] = Variable<String>(countryCode);
    }
    if (!nullToAbsent || experience != null) {
      map['experience'] = Variable<String>(experience);
    }
    if (!nullToAbsent || fishingFrom != null) {
      map['fishing_from'] = Variable<String>(fishingFrom);
    }
    map['fishing_methods'] = Variable<String>(fishingMethods);
    map['version'] = Variable<int>(version);
    return map;
  }

  ProfilesCompanion toCompanion(bool nullToAbsent) {
    return ProfilesCompanion(
      userId: Value(userId),
      publicId: Value(publicId),
      nickname: nickname == null && nullToAbsent
          ? const Value.absent()
          : Value(nickname),
      countryCode: countryCode == null && nullToAbsent
          ? const Value.absent()
          : Value(countryCode),
      experience: experience == null && nullToAbsent
          ? const Value.absent()
          : Value(experience),
      fishingFrom: fishingFrom == null && nullToAbsent
          ? const Value.absent()
          : Value(fishingFrom),
      fishingMethods: Value(fishingMethods),
      version: Value(version),
    );
  }

  factory Profile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Profile(
      userId: serializer.fromJson<String>(json['userId']),
      publicId: serializer.fromJson<String>(json['publicId']),
      nickname: serializer.fromJson<String?>(json['nickname']),
      countryCode: serializer.fromJson<String?>(json['countryCode']),
      experience: serializer.fromJson<String?>(json['experience']),
      fishingFrom: serializer.fromJson<String?>(json['fishingFrom']),
      fishingMethods: serializer.fromJson<String>(json['fishingMethods']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'userId': serializer.toJson<String>(userId),
      'publicId': serializer.toJson<String>(publicId),
      'nickname': serializer.toJson<String?>(nickname),
      'countryCode': serializer.toJson<String?>(countryCode),
      'experience': serializer.toJson<String?>(experience),
      'fishingFrom': serializer.toJson<String?>(fishingFrom),
      'fishingMethods': serializer.toJson<String>(fishingMethods),
      'version': serializer.toJson<int>(version),
    };
  }

  Profile copyWith({
    String? userId,
    String? publicId,
    Value<String?> nickname = const Value.absent(),
    Value<String?> countryCode = const Value.absent(),
    Value<String?> experience = const Value.absent(),
    Value<String?> fishingFrom = const Value.absent(),
    String? fishingMethods,
    int? version,
  }) => Profile(
    userId: userId ?? this.userId,
    publicId: publicId ?? this.publicId,
    nickname: nickname.present ? nickname.value : this.nickname,
    countryCode: countryCode.present ? countryCode.value : this.countryCode,
    experience: experience.present ? experience.value : this.experience,
    fishingFrom: fishingFrom.present ? fishingFrom.value : this.fishingFrom,
    fishingMethods: fishingMethods ?? this.fishingMethods,
    version: version ?? this.version,
  );
  Profile copyWithCompanion(ProfilesCompanion data) {
    return Profile(
      userId: data.userId.present ? data.userId.value : this.userId,
      publicId: data.publicId.present ? data.publicId.value : this.publicId,
      nickname: data.nickname.present ? data.nickname.value : this.nickname,
      countryCode: data.countryCode.present
          ? data.countryCode.value
          : this.countryCode,
      experience: data.experience.present
          ? data.experience.value
          : this.experience,
      fishingFrom: data.fishingFrom.present
          ? data.fishingFrom.value
          : this.fishingFrom,
      fishingMethods: data.fishingMethods.present
          ? data.fishingMethods.value
          : this.fishingMethods,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Profile(')
          ..write('userId: $userId, ')
          ..write('publicId: $publicId, ')
          ..write('nickname: $nickname, ')
          ..write('countryCode: $countryCode, ')
          ..write('experience: $experience, ')
          ..write('fishingFrom: $fishingFrom, ')
          ..write('fishingMethods: $fishingMethods, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    userId,
    publicId,
    nickname,
    countryCode,
    experience,
    fishingFrom,
    fishingMethods,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Profile &&
          other.userId == this.userId &&
          other.publicId == this.publicId &&
          other.nickname == this.nickname &&
          other.countryCode == this.countryCode &&
          other.experience == this.experience &&
          other.fishingFrom == this.fishingFrom &&
          other.fishingMethods == this.fishingMethods &&
          other.version == this.version);
}

class ProfilesCompanion extends UpdateCompanion<Profile> {
  final Value<String> userId;
  final Value<String> publicId;
  final Value<String?> nickname;
  final Value<String?> countryCode;
  final Value<String?> experience;
  final Value<String?> fishingFrom;
  final Value<String> fishingMethods;
  final Value<int> version;
  final Value<int> rowid;
  const ProfilesCompanion({
    this.userId = const Value.absent(),
    this.publicId = const Value.absent(),
    this.nickname = const Value.absent(),
    this.countryCode = const Value.absent(),
    this.experience = const Value.absent(),
    this.fishingFrom = const Value.absent(),
    this.fishingMethods = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProfilesCompanion.insert({
    required String userId,
    required String publicId,
    this.nickname = const Value.absent(),
    this.countryCode = const Value.absent(),
    this.experience = const Value.absent(),
    this.fishingFrom = const Value.absent(),
    this.fishingMethods = const Value.absent(),
    required int version,
    this.rowid = const Value.absent(),
  }) : userId = Value(userId),
       publicId = Value(publicId),
       version = Value(version);
  static Insertable<Profile> custom({
    Expression<String>? userId,
    Expression<String>? publicId,
    Expression<String>? nickname,
    Expression<String>? countryCode,
    Expression<String>? experience,
    Expression<String>? fishingFrom,
    Expression<String>? fishingMethods,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (publicId != null) 'public_id': publicId,
      if (nickname != null) 'nickname': nickname,
      if (countryCode != null) 'country_code': countryCode,
      if (experience != null) 'experience': experience,
      if (fishingFrom != null) 'fishing_from': fishingFrom,
      if (fishingMethods != null) 'fishing_methods': fishingMethods,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProfilesCompanion copyWith({
    Value<String>? userId,
    Value<String>? publicId,
    Value<String?>? nickname,
    Value<String?>? countryCode,
    Value<String?>? experience,
    Value<String?>? fishingFrom,
    Value<String>? fishingMethods,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return ProfilesCompanion(
      userId: userId ?? this.userId,
      publicId: publicId ?? this.publicId,
      nickname: nickname ?? this.nickname,
      countryCode: countryCode ?? this.countryCode,
      experience: experience ?? this.experience,
      fishingFrom: fishingFrom ?? this.fishingFrom,
      fishingMethods: fishingMethods ?? this.fishingMethods,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (publicId.present) {
      map['public_id'] = Variable<String>(publicId.value);
    }
    if (nickname.present) {
      map['nickname'] = Variable<String>(nickname.value);
    }
    if (countryCode.present) {
      map['country_code'] = Variable<String>(countryCode.value);
    }
    if (experience.present) {
      map['experience'] = Variable<String>(experience.value);
    }
    if (fishingFrom.present) {
      map['fishing_from'] = Variable<String>(fishingFrom.value);
    }
    if (fishingMethods.present) {
      map['fishing_methods'] = Variable<String>(fishingMethods.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProfilesCompanion(')
          ..write('userId: $userId, ')
          ..write('publicId: $publicId, ')
          ..write('nickname: $nickname, ')
          ..write('countryCode: $countryCode, ')
          ..write('experience: $experience, ')
          ..write('fishingFrom: $fishingFrom, ')
          ..write('fishingMethods: $fishingMethods, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PreferencesTable extends Preferences
    with TableInfo<$PreferencesTable, Preference> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PreferencesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lengthUnitMeta = const VerificationMeta(
    'lengthUnit',
  );
  @override
  late final GeneratedColumn<String> lengthUnit = GeneratedColumn<String>(
    'length_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _distanceUnitMeta = const VerificationMeta(
    'distanceUnit',
  );
  @override
  late final GeneratedColumn<String> distanceUnit = GeneratedColumn<String>(
    'distance_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weightUnitMeta = const VerificationMeta(
    'weightUnit',
  );
  @override
  late final GeneratedColumn<String> weightUnit = GeneratedColumn<String>(
    'weight_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _temperatureUnitMeta = const VerificationMeta(
    'temperatureUnit',
  );
  @override
  late final GeneratedColumn<String> temperatureUnit = GeneratedColumn<String>(
    'temperature_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _speedUnitMeta = const VerificationMeta(
    'speedUnit',
  );
  @override
  late final GeneratedColumn<String> speedUnit = GeneratedColumn<String>(
    'speed_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pressureUnitMeta = const VerificationMeta(
    'pressureUnit',
  );
  @override
  late final GeneratedColumn<String> pressureUnit = GeneratedColumn<String>(
    'pressure_unit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    userId,
    lengthUnit,
    distanceUnit,
    weightUnit,
    temperatureUnit,
    speedUnit,
    pressureUnit,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'preferences';
  @override
  VerificationContext validateIntegrity(
    Insertable<Preference> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('length_unit')) {
      context.handle(
        _lengthUnitMeta,
        lengthUnit.isAcceptableOrUnknown(data['length_unit']!, _lengthUnitMeta),
      );
    } else if (isInserting) {
      context.missing(_lengthUnitMeta);
    }
    if (data.containsKey('distance_unit')) {
      context.handle(
        _distanceUnitMeta,
        distanceUnit.isAcceptableOrUnknown(
          data['distance_unit']!,
          _distanceUnitMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_distanceUnitMeta);
    }
    if (data.containsKey('weight_unit')) {
      context.handle(
        _weightUnitMeta,
        weightUnit.isAcceptableOrUnknown(data['weight_unit']!, _weightUnitMeta),
      );
    } else if (isInserting) {
      context.missing(_weightUnitMeta);
    }
    if (data.containsKey('temperature_unit')) {
      context.handle(
        _temperatureUnitMeta,
        temperatureUnit.isAcceptableOrUnknown(
          data['temperature_unit']!,
          _temperatureUnitMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_temperatureUnitMeta);
    }
    if (data.containsKey('speed_unit')) {
      context.handle(
        _speedUnitMeta,
        speedUnit.isAcceptableOrUnknown(data['speed_unit']!, _speedUnitMeta),
      );
    } else if (isInserting) {
      context.missing(_speedUnitMeta);
    }
    if (data.containsKey('pressure_unit')) {
      context.handle(
        _pressureUnitMeta,
        pressureUnit.isAcceptableOrUnknown(
          data['pressure_unit']!,
          _pressureUnitMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_pressureUnitMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId};
  @override
  Preference map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Preference(
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      lengthUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}length_unit'],
      )!,
      distanceUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}distance_unit'],
      )!,
      weightUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}weight_unit'],
      )!,
      temperatureUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}temperature_unit'],
      )!,
      speedUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}speed_unit'],
      )!,
      pressureUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pressure_unit'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $PreferencesTable createAlias(String alias) {
    return $PreferencesTable(attachedDatabase, alias);
  }
}

class Preference extends DataClass implements Insertable<Preference> {
  final String userId;
  final String lengthUnit;
  final String distanceUnit;
  final String weightUnit;
  final String temperatureUnit;
  final String speedUnit;
  final String pressureUnit;
  final int version;
  const Preference({
    required this.userId,
    required this.lengthUnit,
    required this.distanceUnit,
    required this.weightUnit,
    required this.temperatureUnit,
    required this.speedUnit,
    required this.pressureUnit,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['length_unit'] = Variable<String>(lengthUnit);
    map['distance_unit'] = Variable<String>(distanceUnit);
    map['weight_unit'] = Variable<String>(weightUnit);
    map['temperature_unit'] = Variable<String>(temperatureUnit);
    map['speed_unit'] = Variable<String>(speedUnit);
    map['pressure_unit'] = Variable<String>(pressureUnit);
    map['version'] = Variable<int>(version);
    return map;
  }

  PreferencesCompanion toCompanion(bool nullToAbsent) {
    return PreferencesCompanion(
      userId: Value(userId),
      lengthUnit: Value(lengthUnit),
      distanceUnit: Value(distanceUnit),
      weightUnit: Value(weightUnit),
      temperatureUnit: Value(temperatureUnit),
      speedUnit: Value(speedUnit),
      pressureUnit: Value(pressureUnit),
      version: Value(version),
    );
  }

  factory Preference.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Preference(
      userId: serializer.fromJson<String>(json['userId']),
      lengthUnit: serializer.fromJson<String>(json['lengthUnit']),
      distanceUnit: serializer.fromJson<String>(json['distanceUnit']),
      weightUnit: serializer.fromJson<String>(json['weightUnit']),
      temperatureUnit: serializer.fromJson<String>(json['temperatureUnit']),
      speedUnit: serializer.fromJson<String>(json['speedUnit']),
      pressureUnit: serializer.fromJson<String>(json['pressureUnit']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'userId': serializer.toJson<String>(userId),
      'lengthUnit': serializer.toJson<String>(lengthUnit),
      'distanceUnit': serializer.toJson<String>(distanceUnit),
      'weightUnit': serializer.toJson<String>(weightUnit),
      'temperatureUnit': serializer.toJson<String>(temperatureUnit),
      'speedUnit': serializer.toJson<String>(speedUnit),
      'pressureUnit': serializer.toJson<String>(pressureUnit),
      'version': serializer.toJson<int>(version),
    };
  }

  Preference copyWith({
    String? userId,
    String? lengthUnit,
    String? distanceUnit,
    String? weightUnit,
    String? temperatureUnit,
    String? speedUnit,
    String? pressureUnit,
    int? version,
  }) => Preference(
    userId: userId ?? this.userId,
    lengthUnit: lengthUnit ?? this.lengthUnit,
    distanceUnit: distanceUnit ?? this.distanceUnit,
    weightUnit: weightUnit ?? this.weightUnit,
    temperatureUnit: temperatureUnit ?? this.temperatureUnit,
    speedUnit: speedUnit ?? this.speedUnit,
    pressureUnit: pressureUnit ?? this.pressureUnit,
    version: version ?? this.version,
  );
  Preference copyWithCompanion(PreferencesCompanion data) {
    return Preference(
      userId: data.userId.present ? data.userId.value : this.userId,
      lengthUnit: data.lengthUnit.present
          ? data.lengthUnit.value
          : this.lengthUnit,
      distanceUnit: data.distanceUnit.present
          ? data.distanceUnit.value
          : this.distanceUnit,
      weightUnit: data.weightUnit.present
          ? data.weightUnit.value
          : this.weightUnit,
      temperatureUnit: data.temperatureUnit.present
          ? data.temperatureUnit.value
          : this.temperatureUnit,
      speedUnit: data.speedUnit.present ? data.speedUnit.value : this.speedUnit,
      pressureUnit: data.pressureUnit.present
          ? data.pressureUnit.value
          : this.pressureUnit,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Preference(')
          ..write('userId: $userId, ')
          ..write('lengthUnit: $lengthUnit, ')
          ..write('distanceUnit: $distanceUnit, ')
          ..write('weightUnit: $weightUnit, ')
          ..write('temperatureUnit: $temperatureUnit, ')
          ..write('speedUnit: $speedUnit, ')
          ..write('pressureUnit: $pressureUnit, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    userId,
    lengthUnit,
    distanceUnit,
    weightUnit,
    temperatureUnit,
    speedUnit,
    pressureUnit,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Preference &&
          other.userId == this.userId &&
          other.lengthUnit == this.lengthUnit &&
          other.distanceUnit == this.distanceUnit &&
          other.weightUnit == this.weightUnit &&
          other.temperatureUnit == this.temperatureUnit &&
          other.speedUnit == this.speedUnit &&
          other.pressureUnit == this.pressureUnit &&
          other.version == this.version);
}

class PreferencesCompanion extends UpdateCompanion<Preference> {
  final Value<String> userId;
  final Value<String> lengthUnit;
  final Value<String> distanceUnit;
  final Value<String> weightUnit;
  final Value<String> temperatureUnit;
  final Value<String> speedUnit;
  final Value<String> pressureUnit;
  final Value<int> version;
  final Value<int> rowid;
  const PreferencesCompanion({
    this.userId = const Value.absent(),
    this.lengthUnit = const Value.absent(),
    this.distanceUnit = const Value.absent(),
    this.weightUnit = const Value.absent(),
    this.temperatureUnit = const Value.absent(),
    this.speedUnit = const Value.absent(),
    this.pressureUnit = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PreferencesCompanion.insert({
    required String userId,
    required String lengthUnit,
    required String distanceUnit,
    required String weightUnit,
    required String temperatureUnit,
    required String speedUnit,
    required String pressureUnit,
    required int version,
    this.rowid = const Value.absent(),
  }) : userId = Value(userId),
       lengthUnit = Value(lengthUnit),
       distanceUnit = Value(distanceUnit),
       weightUnit = Value(weightUnit),
       temperatureUnit = Value(temperatureUnit),
       speedUnit = Value(speedUnit),
       pressureUnit = Value(pressureUnit),
       version = Value(version);
  static Insertable<Preference> custom({
    Expression<String>? userId,
    Expression<String>? lengthUnit,
    Expression<String>? distanceUnit,
    Expression<String>? weightUnit,
    Expression<String>? temperatureUnit,
    Expression<String>? speedUnit,
    Expression<String>? pressureUnit,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (lengthUnit != null) 'length_unit': lengthUnit,
      if (distanceUnit != null) 'distance_unit': distanceUnit,
      if (weightUnit != null) 'weight_unit': weightUnit,
      if (temperatureUnit != null) 'temperature_unit': temperatureUnit,
      if (speedUnit != null) 'speed_unit': speedUnit,
      if (pressureUnit != null) 'pressure_unit': pressureUnit,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PreferencesCompanion copyWith({
    Value<String>? userId,
    Value<String>? lengthUnit,
    Value<String>? distanceUnit,
    Value<String>? weightUnit,
    Value<String>? temperatureUnit,
    Value<String>? speedUnit,
    Value<String>? pressureUnit,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return PreferencesCompanion(
      userId: userId ?? this.userId,
      lengthUnit: lengthUnit ?? this.lengthUnit,
      distanceUnit: distanceUnit ?? this.distanceUnit,
      weightUnit: weightUnit ?? this.weightUnit,
      temperatureUnit: temperatureUnit ?? this.temperatureUnit,
      speedUnit: speedUnit ?? this.speedUnit,
      pressureUnit: pressureUnit ?? this.pressureUnit,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (lengthUnit.present) {
      map['length_unit'] = Variable<String>(lengthUnit.value);
    }
    if (distanceUnit.present) {
      map['distance_unit'] = Variable<String>(distanceUnit.value);
    }
    if (weightUnit.present) {
      map['weight_unit'] = Variable<String>(weightUnit.value);
    }
    if (temperatureUnit.present) {
      map['temperature_unit'] = Variable<String>(temperatureUnit.value);
    }
    if (speedUnit.present) {
      map['speed_unit'] = Variable<String>(speedUnit.value);
    }
    if (pressureUnit.present) {
      map['pressure_unit'] = Variable<String>(pressureUnit.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PreferencesCompanion(')
          ..write('userId: $userId, ')
          ..write('lengthUnit: $lengthUnit, ')
          ..write('distanceUnit: $distanceUnit, ')
          ..write('weightUnit: $weightUnit, ')
          ..write('temperatureUnit: $temperatureUnit, ')
          ..write('speedUnit: $speedUnit, ')
          ..write('pressureUnit: $pressureUnit, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WeatherSnapshotsTable extends WeatherSnapshots
    with TableInfo<$WeatherSnapshotsTable, WeatherSnapshot> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WeatherSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _latitudeMeta = const VerificationMeta(
    'latitude',
  );
  @override
  late final GeneratedColumn<double> latitude = GeneratedColumn<double>(
    'latitude',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _longitudeMeta = const VerificationMeta(
    'longitude',
  );
  @override
  late final GeneratedColumn<double> longitude = GeneratedColumn<double>(
    'longitude',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    kind,
    latitude,
    longitude,
    payload,
    fetchedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'weather_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<WeatherSnapshot> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('latitude')) {
      context.handle(
        _latitudeMeta,
        latitude.isAcceptableOrUnknown(data['latitude']!, _latitudeMeta),
      );
    } else if (isInserting) {
      context.missing(_latitudeMeta);
    }
    if (data.containsKey('longitude')) {
      context.handle(
        _longitudeMeta,
        longitude.isAcceptableOrUnknown(data['longitude']!, _longitudeMeta),
      );
    } else if (isInserting) {
      context.missing(_longitudeMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {kind};
  @override
  WeatherSnapshot map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WeatherSnapshot(
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      latitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}latitude'],
      )!,
      longitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}longitude'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $WeatherSnapshotsTable createAlias(String alias) {
    return $WeatherSnapshotsTable(attachedDatabase, alias);
  }
}

class WeatherSnapshot extends DataClass implements Insertable<WeatherSnapshot> {
  final String kind;
  final double latitude;
  final double longitude;

  /// The API response `data` object as JSON.
  final String payload;
  final DateTime fetchedAt;
  const WeatherSnapshot({
    required this.kind,
    required this.latitude,
    required this.longitude,
    required this.payload,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['kind'] = Variable<String>(kind);
    map['latitude'] = Variable<double>(latitude);
    map['longitude'] = Variable<double>(longitude);
    map['payload'] = Variable<String>(payload);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  WeatherSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return WeatherSnapshotsCompanion(
      kind: Value(kind),
      latitude: Value(latitude),
      longitude: Value(longitude),
      payload: Value(payload),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory WeatherSnapshot.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WeatherSnapshot(
      kind: serializer.fromJson<String>(json['kind']),
      latitude: serializer.fromJson<double>(json['latitude']),
      longitude: serializer.fromJson<double>(json['longitude']),
      payload: serializer.fromJson<String>(json['payload']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'kind': serializer.toJson<String>(kind),
      'latitude': serializer.toJson<double>(latitude),
      'longitude': serializer.toJson<double>(longitude),
      'payload': serializer.toJson<String>(payload),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  WeatherSnapshot copyWith({
    String? kind,
    double? latitude,
    double? longitude,
    String? payload,
    DateTime? fetchedAt,
  }) => WeatherSnapshot(
    kind: kind ?? this.kind,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    payload: payload ?? this.payload,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  WeatherSnapshot copyWithCompanion(WeatherSnapshotsCompanion data) {
    return WeatherSnapshot(
      kind: data.kind.present ? data.kind.value : this.kind,
      latitude: data.latitude.present ? data.latitude.value : this.latitude,
      longitude: data.longitude.present ? data.longitude.value : this.longitude,
      payload: data.payload.present ? data.payload.value : this.payload,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WeatherSnapshot(')
          ..write('kind: $kind, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(kind, latitude, longitude, payload, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WeatherSnapshot &&
          other.kind == this.kind &&
          other.latitude == this.latitude &&
          other.longitude == this.longitude &&
          other.payload == this.payload &&
          other.fetchedAt == this.fetchedAt);
}

class WeatherSnapshotsCompanion extends UpdateCompanion<WeatherSnapshot> {
  final Value<String> kind;
  final Value<double> latitude;
  final Value<double> longitude;
  final Value<String> payload;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const WeatherSnapshotsCompanion({
    this.kind = const Value.absent(),
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    this.payload = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WeatherSnapshotsCompanion.insert({
    required String kind,
    required double latitude,
    required double longitude,
    required String payload,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : kind = Value(kind),
       latitude = Value(latitude),
       longitude = Value(longitude),
       payload = Value(payload),
       fetchedAt = Value(fetchedAt);
  static Insertable<WeatherSnapshot> custom({
    Expression<String>? kind,
    Expression<double>? latitude,
    Expression<double>? longitude,
    Expression<String>? payload,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (kind != null) 'kind': kind,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (payload != null) 'payload': payload,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WeatherSnapshotsCompanion copyWith({
    Value<String>? kind,
    Value<double>? latitude,
    Value<double>? longitude,
    Value<String>? payload,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return WeatherSnapshotsCompanion(
      kind: kind ?? this.kind,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      payload: payload ?? this.payload,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (latitude.present) {
      map['latitude'] = Variable<double>(latitude.value);
    }
    if (longitude.present) {
      map['longitude'] = Variable<double>(longitude.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WeatherSnapshotsCompanion(')
          ..write('kind: $kind, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WaterbodyCardsTable extends WaterbodyCards
    with TableInfo<$WaterbodyCardsTable, WaterbodyCardRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WaterbodyCardsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _outlineMeta = const VerificationMeta(
    'outline',
  );
  @override
  late final GeneratedColumn<String> outline = GeneratedColumn<String>(
    'outline',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _minLatitudeMeta = const VerificationMeta(
    'minLatitude',
  );
  @override
  late final GeneratedColumn<double> minLatitude = GeneratedColumn<double>(
    'min_latitude',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _minLongitudeMeta = const VerificationMeta(
    'minLongitude',
  );
  @override
  late final GeneratedColumn<double> minLongitude = GeneratedColumn<double>(
    'min_longitude',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _maxLatitudeMeta = const VerificationMeta(
    'maxLatitude',
  );
  @override
  late final GeneratedColumn<double> maxLatitude = GeneratedColumn<double>(
    'max_latitude',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _maxLongitudeMeta = const VerificationMeta(
    'maxLongitude',
  );
  @override
  late final GeneratedColumn<double> maxLongitude = GeneratedColumn<double>(
    'max_longitude',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _depthsMeta = const VerificationMeta('depths');
  @override
  late final GeneratedColumn<String> depths = GeneratedColumn<String>(
    'depths',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _detailsMeta = const VerificationMeta(
    'details',
  );
  @override
  late final GeneratedColumn<String> details = GeneratedColumn<String>(
    'details',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _weatherMeta = const VerificationMeta(
    'weather',
  );
  @override
  late final GeneratedColumn<String> weather = GeneratedColumn<String>(
    'weather',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _weatherFetchedAtMeta = const VerificationMeta(
    'weatherFetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> weatherFetchedAt =
      GeneratedColumn<DateTime>(
        'weather_fetched_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _viewedAtMeta = const VerificationMeta(
    'viewedAt',
  );
  @override
  late final GeneratedColumn<DateTime> viewedAt = GeneratedColumn<DateTime>(
    'viewed_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    outline,
    minLatitude,
    minLongitude,
    maxLatitude,
    maxLongitude,
    depths,
    details,
    weather,
    weatherFetchedAt,
    fetchedAt,
    viewedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'waterbody_cards';
  @override
  VerificationContext validateIntegrity(
    Insertable<WaterbodyCardRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('outline')) {
      context.handle(
        _outlineMeta,
        outline.isAcceptableOrUnknown(data['outline']!, _outlineMeta),
      );
    } else if (isInserting) {
      context.missing(_outlineMeta);
    }
    if (data.containsKey('min_latitude')) {
      context.handle(
        _minLatitudeMeta,
        minLatitude.isAcceptableOrUnknown(
          data['min_latitude']!,
          _minLatitudeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_minLatitudeMeta);
    }
    if (data.containsKey('min_longitude')) {
      context.handle(
        _minLongitudeMeta,
        minLongitude.isAcceptableOrUnknown(
          data['min_longitude']!,
          _minLongitudeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_minLongitudeMeta);
    }
    if (data.containsKey('max_latitude')) {
      context.handle(
        _maxLatitudeMeta,
        maxLatitude.isAcceptableOrUnknown(
          data['max_latitude']!,
          _maxLatitudeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_maxLatitudeMeta);
    }
    if (data.containsKey('max_longitude')) {
      context.handle(
        _maxLongitudeMeta,
        maxLongitude.isAcceptableOrUnknown(
          data['max_longitude']!,
          _maxLongitudeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_maxLongitudeMeta);
    }
    if (data.containsKey('depths')) {
      context.handle(
        _depthsMeta,
        depths.isAcceptableOrUnknown(data['depths']!, _depthsMeta),
      );
    } else if (isInserting) {
      context.missing(_depthsMeta);
    }
    if (data.containsKey('details')) {
      context.handle(
        _detailsMeta,
        details.isAcceptableOrUnknown(data['details']!, _detailsMeta),
      );
    }
    if (data.containsKey('weather')) {
      context.handle(
        _weatherMeta,
        weather.isAcceptableOrUnknown(data['weather']!, _weatherMeta),
      );
    }
    if (data.containsKey('weather_fetched_at')) {
      context.handle(
        _weatherFetchedAtMeta,
        weatherFetchedAt.isAcceptableOrUnknown(
          data['weather_fetched_at']!,
          _weatherFetchedAtMeta,
        ),
      );
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    if (data.containsKey('viewed_at')) {
      context.handle(
        _viewedAtMeta,
        viewedAt.isAcceptableOrUnknown(data['viewed_at']!, _viewedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_viewedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WaterbodyCardRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WaterbodyCardRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      outline: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}outline'],
      )!,
      minLatitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}min_latitude'],
      )!,
      minLongitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}min_longitude'],
      )!,
      maxLatitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}max_latitude'],
      )!,
      maxLongitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}max_longitude'],
      )!,
      depths: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}depths'],
      )!,
      details: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}details'],
      ),
      weather: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}weather'],
      ),
      weatherFetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}weather_fetched_at'],
      ),
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
      viewedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}viewed_at'],
      )!,
    );
  }

  @override
  $WaterbodyCardsTable createAlias(String alias) {
    return $WaterbodyCardsTable(attachedDatabase, alias);
  }
}

class WaterbodyCardRow extends DataClass
    implements Insertable<WaterbodyCardRow> {
  final String id;
  final String? name;

  /// GeoJSON Polygon or MultiPolygon of the shoreline (simplified).
  final String outline;

  /// Bounding box of [outline] for the lookup prefilter.
  final double minLatitude;
  final double minLongitude;
  final double maxLatitude;
  final double maxLongitude;

  /// `GET /waterbodies/{id}/depths` `data` object as JSON.
  final String depths;

  /// `GET /waterbodies/{id}` `data` object without the outline (v4).
  final String? details;

  /// `GET /weather/forecast` `data` object for a point inside it (v4).
  final String? weather;
  final DateTime? weatherFetchedAt;
  final DateTime fetchedAt;
  final DateTime viewedAt;
  const WaterbodyCardRow({
    required this.id,
    this.name,
    required this.outline,
    required this.minLatitude,
    required this.minLongitude,
    required this.maxLatitude,
    required this.maxLongitude,
    required this.depths,
    this.details,
    this.weather,
    this.weatherFetchedAt,
    required this.fetchedAt,
    required this.viewedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    map['outline'] = Variable<String>(outline);
    map['min_latitude'] = Variable<double>(minLatitude);
    map['min_longitude'] = Variable<double>(minLongitude);
    map['max_latitude'] = Variable<double>(maxLatitude);
    map['max_longitude'] = Variable<double>(maxLongitude);
    map['depths'] = Variable<String>(depths);
    if (!nullToAbsent || details != null) {
      map['details'] = Variable<String>(details);
    }
    if (!nullToAbsent || weather != null) {
      map['weather'] = Variable<String>(weather);
    }
    if (!nullToAbsent || weatherFetchedAt != null) {
      map['weather_fetched_at'] = Variable<DateTime>(weatherFetchedAt);
    }
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    map['viewed_at'] = Variable<DateTime>(viewedAt);
    return map;
  }

  WaterbodyCardsCompanion toCompanion(bool nullToAbsent) {
    return WaterbodyCardsCompanion(
      id: Value(id),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      outline: Value(outline),
      minLatitude: Value(minLatitude),
      minLongitude: Value(minLongitude),
      maxLatitude: Value(maxLatitude),
      maxLongitude: Value(maxLongitude),
      depths: Value(depths),
      details: details == null && nullToAbsent
          ? const Value.absent()
          : Value(details),
      weather: weather == null && nullToAbsent
          ? const Value.absent()
          : Value(weather),
      weatherFetchedAt: weatherFetchedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(weatherFetchedAt),
      fetchedAt: Value(fetchedAt),
      viewedAt: Value(viewedAt),
    );
  }

  factory WaterbodyCardRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WaterbodyCardRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String?>(json['name']),
      outline: serializer.fromJson<String>(json['outline']),
      minLatitude: serializer.fromJson<double>(json['minLatitude']),
      minLongitude: serializer.fromJson<double>(json['minLongitude']),
      maxLatitude: serializer.fromJson<double>(json['maxLatitude']),
      maxLongitude: serializer.fromJson<double>(json['maxLongitude']),
      depths: serializer.fromJson<String>(json['depths']),
      details: serializer.fromJson<String?>(json['details']),
      weather: serializer.fromJson<String?>(json['weather']),
      weatherFetchedAt: serializer.fromJson<DateTime?>(
        json['weatherFetchedAt'],
      ),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
      viewedAt: serializer.fromJson<DateTime>(json['viewedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String?>(name),
      'outline': serializer.toJson<String>(outline),
      'minLatitude': serializer.toJson<double>(minLatitude),
      'minLongitude': serializer.toJson<double>(minLongitude),
      'maxLatitude': serializer.toJson<double>(maxLatitude),
      'maxLongitude': serializer.toJson<double>(maxLongitude),
      'depths': serializer.toJson<String>(depths),
      'details': serializer.toJson<String?>(details),
      'weather': serializer.toJson<String?>(weather),
      'weatherFetchedAt': serializer.toJson<DateTime?>(weatherFetchedAt),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
      'viewedAt': serializer.toJson<DateTime>(viewedAt),
    };
  }

  WaterbodyCardRow copyWith({
    String? id,
    Value<String?> name = const Value.absent(),
    String? outline,
    double? minLatitude,
    double? minLongitude,
    double? maxLatitude,
    double? maxLongitude,
    String? depths,
    Value<String?> details = const Value.absent(),
    Value<String?> weather = const Value.absent(),
    Value<DateTime?> weatherFetchedAt = const Value.absent(),
    DateTime? fetchedAt,
    DateTime? viewedAt,
  }) => WaterbodyCardRow(
    id: id ?? this.id,
    name: name.present ? name.value : this.name,
    outline: outline ?? this.outline,
    minLatitude: minLatitude ?? this.minLatitude,
    minLongitude: minLongitude ?? this.minLongitude,
    maxLatitude: maxLatitude ?? this.maxLatitude,
    maxLongitude: maxLongitude ?? this.maxLongitude,
    depths: depths ?? this.depths,
    details: details.present ? details.value : this.details,
    weather: weather.present ? weather.value : this.weather,
    weatherFetchedAt: weatherFetchedAt.present
        ? weatherFetchedAt.value
        : this.weatherFetchedAt,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    viewedAt: viewedAt ?? this.viewedAt,
  );
  WaterbodyCardRow copyWithCompanion(WaterbodyCardsCompanion data) {
    return WaterbodyCardRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      outline: data.outline.present ? data.outline.value : this.outline,
      minLatitude: data.minLatitude.present
          ? data.minLatitude.value
          : this.minLatitude,
      minLongitude: data.minLongitude.present
          ? data.minLongitude.value
          : this.minLongitude,
      maxLatitude: data.maxLatitude.present
          ? data.maxLatitude.value
          : this.maxLatitude,
      maxLongitude: data.maxLongitude.present
          ? data.maxLongitude.value
          : this.maxLongitude,
      depths: data.depths.present ? data.depths.value : this.depths,
      details: data.details.present ? data.details.value : this.details,
      weather: data.weather.present ? data.weather.value : this.weather,
      weatherFetchedAt: data.weatherFetchedAt.present
          ? data.weatherFetchedAt.value
          : this.weatherFetchedAt,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
      viewedAt: data.viewedAt.present ? data.viewedAt.value : this.viewedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WaterbodyCardRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('outline: $outline, ')
          ..write('minLatitude: $minLatitude, ')
          ..write('minLongitude: $minLongitude, ')
          ..write('maxLatitude: $maxLatitude, ')
          ..write('maxLongitude: $maxLongitude, ')
          ..write('depths: $depths, ')
          ..write('details: $details, ')
          ..write('weather: $weather, ')
          ..write('weatherFetchedAt: $weatherFetchedAt, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('viewedAt: $viewedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    outline,
    minLatitude,
    minLongitude,
    maxLatitude,
    maxLongitude,
    depths,
    details,
    weather,
    weatherFetchedAt,
    fetchedAt,
    viewedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaterbodyCardRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.outline == this.outline &&
          other.minLatitude == this.minLatitude &&
          other.minLongitude == this.minLongitude &&
          other.maxLatitude == this.maxLatitude &&
          other.maxLongitude == this.maxLongitude &&
          other.depths == this.depths &&
          other.details == this.details &&
          other.weather == this.weather &&
          other.weatherFetchedAt == this.weatherFetchedAt &&
          other.fetchedAt == this.fetchedAt &&
          other.viewedAt == this.viewedAt);
}

class WaterbodyCardsCompanion extends UpdateCompanion<WaterbodyCardRow> {
  final Value<String> id;
  final Value<String?> name;
  final Value<String> outline;
  final Value<double> minLatitude;
  final Value<double> minLongitude;
  final Value<double> maxLatitude;
  final Value<double> maxLongitude;
  final Value<String> depths;
  final Value<String?> details;
  final Value<String?> weather;
  final Value<DateTime?> weatherFetchedAt;
  final Value<DateTime> fetchedAt;
  final Value<DateTime> viewedAt;
  final Value<int> rowid;
  const WaterbodyCardsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.outline = const Value.absent(),
    this.minLatitude = const Value.absent(),
    this.minLongitude = const Value.absent(),
    this.maxLatitude = const Value.absent(),
    this.maxLongitude = const Value.absent(),
    this.depths = const Value.absent(),
    this.details = const Value.absent(),
    this.weather = const Value.absent(),
    this.weatherFetchedAt = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.viewedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WaterbodyCardsCompanion.insert({
    required String id,
    this.name = const Value.absent(),
    required String outline,
    required double minLatitude,
    required double minLongitude,
    required double maxLatitude,
    required double maxLongitude,
    required String depths,
    this.details = const Value.absent(),
    this.weather = const Value.absent(),
    this.weatherFetchedAt = const Value.absent(),
    required DateTime fetchedAt,
    required DateTime viewedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       outline = Value(outline),
       minLatitude = Value(minLatitude),
       minLongitude = Value(minLongitude),
       maxLatitude = Value(maxLatitude),
       maxLongitude = Value(maxLongitude),
       depths = Value(depths),
       fetchedAt = Value(fetchedAt),
       viewedAt = Value(viewedAt);
  static Insertable<WaterbodyCardRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? outline,
    Expression<double>? minLatitude,
    Expression<double>? minLongitude,
    Expression<double>? maxLatitude,
    Expression<double>? maxLongitude,
    Expression<String>? depths,
    Expression<String>? details,
    Expression<String>? weather,
    Expression<DateTime>? weatherFetchedAt,
    Expression<DateTime>? fetchedAt,
    Expression<DateTime>? viewedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (outline != null) 'outline': outline,
      if (minLatitude != null) 'min_latitude': minLatitude,
      if (minLongitude != null) 'min_longitude': minLongitude,
      if (maxLatitude != null) 'max_latitude': maxLatitude,
      if (maxLongitude != null) 'max_longitude': maxLongitude,
      if (depths != null) 'depths': depths,
      if (details != null) 'details': details,
      if (weather != null) 'weather': weather,
      if (weatherFetchedAt != null) 'weather_fetched_at': weatherFetchedAt,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (viewedAt != null) 'viewed_at': viewedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WaterbodyCardsCompanion copyWith({
    Value<String>? id,
    Value<String?>? name,
    Value<String>? outline,
    Value<double>? minLatitude,
    Value<double>? minLongitude,
    Value<double>? maxLatitude,
    Value<double>? maxLongitude,
    Value<String>? depths,
    Value<String?>? details,
    Value<String?>? weather,
    Value<DateTime?>? weatherFetchedAt,
    Value<DateTime>? fetchedAt,
    Value<DateTime>? viewedAt,
    Value<int>? rowid,
  }) {
    return WaterbodyCardsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      outline: outline ?? this.outline,
      minLatitude: minLatitude ?? this.minLatitude,
      minLongitude: minLongitude ?? this.minLongitude,
      maxLatitude: maxLatitude ?? this.maxLatitude,
      maxLongitude: maxLongitude ?? this.maxLongitude,
      depths: depths ?? this.depths,
      details: details ?? this.details,
      weather: weather ?? this.weather,
      weatherFetchedAt: weatherFetchedAt ?? this.weatherFetchedAt,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      viewedAt: viewedAt ?? this.viewedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (outline.present) {
      map['outline'] = Variable<String>(outline.value);
    }
    if (minLatitude.present) {
      map['min_latitude'] = Variable<double>(minLatitude.value);
    }
    if (minLongitude.present) {
      map['min_longitude'] = Variable<double>(minLongitude.value);
    }
    if (maxLatitude.present) {
      map['max_latitude'] = Variable<double>(maxLatitude.value);
    }
    if (maxLongitude.present) {
      map['max_longitude'] = Variable<double>(maxLongitude.value);
    }
    if (depths.present) {
      map['depths'] = Variable<String>(depths.value);
    }
    if (details.present) {
      map['details'] = Variable<String>(details.value);
    }
    if (weather.present) {
      map['weather'] = Variable<String>(weather.value);
    }
    if (weatherFetchedAt.present) {
      map['weather_fetched_at'] = Variable<DateTime>(weatherFetchedAt.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (viewedAt.present) {
      map['viewed_at'] = Variable<DateTime>(viewedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WaterbodyCardsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('outline: $outline, ')
          ..write('minLatitude: $minLatitude, ')
          ..write('minLongitude: $minLongitude, ')
          ..write('maxLatitude: $maxLatitude, ')
          ..write('maxLongitude: $maxLongitude, ')
          ..write('depths: $depths, ')
          ..write('details: $details, ')
          ..write('weather: $weather, ')
          ..write('weatherFetchedAt: $weatherFetchedAt, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('viewedAt: $viewedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoriteWaterbodiesTable extends FavoriteWaterbodies
    with TableInfo<$FavoriteWaterbodiesTable, FavoriteWaterbodyRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteWaterbodiesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _waterbodyIdMeta = const VerificationMeta(
    'waterbodyId',
  );
  @override
  late final GeneratedColumn<String> waterbodyId = GeneratedColumn<String>(
    'waterbody_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _latitudeMeta = const VerificationMeta(
    'latitude',
  );
  @override
  late final GeneratedColumn<double> latitude = GeneratedColumn<double>(
    'latitude',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _longitudeMeta = const VerificationMeta(
    'longitude',
  );
  @override
  late final GeneratedColumn<double> longitude = GeneratedColumn<double>(
    'longitude',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    userId,
    waterbodyId,
    name,
    latitude,
    longitude,
    addedAt,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_waterbodies';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteWaterbodyRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('waterbody_id')) {
      context.handle(
        _waterbodyIdMeta,
        waterbodyId.isAcceptableOrUnknown(
          data['waterbody_id']!,
          _waterbodyIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_waterbodyIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('latitude')) {
      context.handle(
        _latitudeMeta,
        latitude.isAcceptableOrUnknown(data['latitude']!, _latitudeMeta),
      );
    }
    if (data.containsKey('longitude')) {
      context.handle(
        _longitudeMeta,
        longitude.isAcceptableOrUnknown(data['longitude']!, _longitudeMeta),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId, waterbodyId};
  @override
  FavoriteWaterbodyRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteWaterbodyRow(
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      waterbodyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}waterbody_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      latitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}latitude'],
      ),
      longitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}longitude'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $FavoriteWaterbodiesTable createAlias(String alias) {
    return $FavoriteWaterbodiesTable(attachedDatabase, alias);
  }
}

class FavoriteWaterbodyRow extends DataClass
    implements Insertable<FavoriteWaterbodyRow> {
  final String userId;
  final String waterbodyId;
  final String? name;
  final double? latitude;
  final double? longitude;
  final DateTime addedAt;

  /// Server version; 0 until the server confirms it.
  final int version;
  const FavoriteWaterbodyRow({
    required this.userId,
    required this.waterbodyId,
    this.name,
    this.latitude,
    this.longitude,
    required this.addedAt,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['waterbody_id'] = Variable<String>(waterbodyId);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    if (!nullToAbsent || latitude != null) {
      map['latitude'] = Variable<double>(latitude);
    }
    if (!nullToAbsent || longitude != null) {
      map['longitude'] = Variable<double>(longitude);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    map['version'] = Variable<int>(version);
    return map;
  }

  FavoriteWaterbodiesCompanion toCompanion(bool nullToAbsent) {
    return FavoriteWaterbodiesCompanion(
      userId: Value(userId),
      waterbodyId: Value(waterbodyId),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      latitude: latitude == null && nullToAbsent
          ? const Value.absent()
          : Value(latitude),
      longitude: longitude == null && nullToAbsent
          ? const Value.absent()
          : Value(longitude),
      addedAt: Value(addedAt),
      version: Value(version),
    );
  }

  factory FavoriteWaterbodyRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteWaterbodyRow(
      userId: serializer.fromJson<String>(json['userId']),
      waterbodyId: serializer.fromJson<String>(json['waterbodyId']),
      name: serializer.fromJson<String?>(json['name']),
      latitude: serializer.fromJson<double?>(json['latitude']),
      longitude: serializer.fromJson<double?>(json['longitude']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'userId': serializer.toJson<String>(userId),
      'waterbodyId': serializer.toJson<String>(waterbodyId),
      'name': serializer.toJson<String?>(name),
      'latitude': serializer.toJson<double?>(latitude),
      'longitude': serializer.toJson<double?>(longitude),
      'addedAt': serializer.toJson<DateTime>(addedAt),
      'version': serializer.toJson<int>(version),
    };
  }

  FavoriteWaterbodyRow copyWith({
    String? userId,
    String? waterbodyId,
    Value<String?> name = const Value.absent(),
    Value<double?> latitude = const Value.absent(),
    Value<double?> longitude = const Value.absent(),
    DateTime? addedAt,
    int? version,
  }) => FavoriteWaterbodyRow(
    userId: userId ?? this.userId,
    waterbodyId: waterbodyId ?? this.waterbodyId,
    name: name.present ? name.value : this.name,
    latitude: latitude.present ? latitude.value : this.latitude,
    longitude: longitude.present ? longitude.value : this.longitude,
    addedAt: addedAt ?? this.addedAt,
    version: version ?? this.version,
  );
  FavoriteWaterbodyRow copyWithCompanion(FavoriteWaterbodiesCompanion data) {
    return FavoriteWaterbodyRow(
      userId: data.userId.present ? data.userId.value : this.userId,
      waterbodyId: data.waterbodyId.present
          ? data.waterbodyId.value
          : this.waterbodyId,
      name: data.name.present ? data.name.value : this.name,
      latitude: data.latitude.present ? data.latitude.value : this.latitude,
      longitude: data.longitude.present ? data.longitude.value : this.longitude,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteWaterbodyRow(')
          ..write('userId: $userId, ')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('name: $name, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('addedAt: $addedAt, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    userId,
    waterbodyId,
    name,
    latitude,
    longitude,
    addedAt,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteWaterbodyRow &&
          other.userId == this.userId &&
          other.waterbodyId == this.waterbodyId &&
          other.name == this.name &&
          other.latitude == this.latitude &&
          other.longitude == this.longitude &&
          other.addedAt == this.addedAt &&
          other.version == this.version);
}

class FavoriteWaterbodiesCompanion
    extends UpdateCompanion<FavoriteWaterbodyRow> {
  final Value<String> userId;
  final Value<String> waterbodyId;
  final Value<String?> name;
  final Value<double?> latitude;
  final Value<double?> longitude;
  final Value<DateTime> addedAt;
  final Value<int> version;
  final Value<int> rowid;
  const FavoriteWaterbodiesCompanion({
    this.userId = const Value.absent(),
    this.waterbodyId = const Value.absent(),
    this.name = const Value.absent(),
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteWaterbodiesCompanion.insert({
    required String userId,
    required String waterbodyId,
    this.name = const Value.absent(),
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    required DateTime addedAt,
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : userId = Value(userId),
       waterbodyId = Value(waterbodyId),
       addedAt = Value(addedAt);
  static Insertable<FavoriteWaterbodyRow> custom({
    Expression<String>? userId,
    Expression<String>? waterbodyId,
    Expression<String>? name,
    Expression<double>? latitude,
    Expression<double>? longitude,
    Expression<DateTime>? addedAt,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (waterbodyId != null) 'waterbody_id': waterbodyId,
      if (name != null) 'name': name,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (addedAt != null) 'added_at': addedAt,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteWaterbodiesCompanion copyWith({
    Value<String>? userId,
    Value<String>? waterbodyId,
    Value<String?>? name,
    Value<double?>? latitude,
    Value<double?>? longitude,
    Value<DateTime>? addedAt,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return FavoriteWaterbodiesCompanion(
      userId: userId ?? this.userId,
      waterbodyId: waterbodyId ?? this.waterbodyId,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      addedAt: addedAt ?? this.addedAt,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (waterbodyId.present) {
      map['waterbody_id'] = Variable<String>(waterbodyId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (latitude.present) {
      map['latitude'] = Variable<double>(latitude.value);
    }
    if (longitude.present) {
      map['longitude'] = Variable<double>(longitude.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteWaterbodiesCompanion(')
          ..write('userId: $userId, ')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('name: $name, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('addedAt: $addedAt, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CachedImagesTable extends CachedImages
    with TableInfo<$CachedImagesTable, CachedImage> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CachedImagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _urlMeta = const VerificationMeta('url');
  @override
  late final GeneratedColumn<String> url = GeneratedColumn<String>(
    'url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bytesMeta = const VerificationMeta('bytes');
  @override
  late final GeneratedColumn<Uint8List> bytes = GeneratedColumn<Uint8List>(
    'bytes',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [url, bytes, fetchedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cached_images';
  @override
  VerificationContext validateIntegrity(
    Insertable<CachedImage> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('url')) {
      context.handle(
        _urlMeta,
        url.isAcceptableOrUnknown(data['url']!, _urlMeta),
      );
    } else if (isInserting) {
      context.missing(_urlMeta);
    }
    if (data.containsKey('bytes')) {
      context.handle(
        _bytesMeta,
        bytes.isAcceptableOrUnknown(data['bytes']!, _bytesMeta),
      );
    } else if (isInserting) {
      context.missing(_bytesMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {url};
  @override
  CachedImage map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CachedImage(
      url: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}url'],
      )!,
      bytes: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}bytes'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $CachedImagesTable createAlias(String alias) {
    return $CachedImagesTable(attachedDatabase, alias);
  }
}

class CachedImage extends DataClass implements Insertable<CachedImage> {
  /// The path the API gave, relative to its root (includes a version).
  final String url;
  final Uint8List bytes;
  final DateTime fetchedAt;
  const CachedImage({
    required this.url,
    required this.bytes,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['url'] = Variable<String>(url);
    map['bytes'] = Variable<Uint8List>(bytes);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  CachedImagesCompanion toCompanion(bool nullToAbsent) {
    return CachedImagesCompanion(
      url: Value(url),
      bytes: Value(bytes),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory CachedImage.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CachedImage(
      url: serializer.fromJson<String>(json['url']),
      bytes: serializer.fromJson<Uint8List>(json['bytes']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'url': serializer.toJson<String>(url),
      'bytes': serializer.toJson<Uint8List>(bytes),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  CachedImage copyWith({String? url, Uint8List? bytes, DateTime? fetchedAt}) =>
      CachedImage(
        url: url ?? this.url,
        bytes: bytes ?? this.bytes,
        fetchedAt: fetchedAt ?? this.fetchedAt,
      );
  CachedImage copyWithCompanion(CachedImagesCompanion data) {
    return CachedImage(
      url: data.url.present ? data.url.value : this.url,
      bytes: data.bytes.present ? data.bytes.value : this.bytes,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CachedImage(')
          ..write('url: $url, ')
          ..write('bytes: $bytes, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(url, $driftBlobEquality.hash(bytes), fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CachedImage &&
          other.url == this.url &&
          $driftBlobEquality.equals(other.bytes, this.bytes) &&
          other.fetchedAt == this.fetchedAt);
}

class CachedImagesCompanion extends UpdateCompanion<CachedImage> {
  final Value<String> url;
  final Value<Uint8List> bytes;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const CachedImagesCompanion({
    this.url = const Value.absent(),
    this.bytes = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CachedImagesCompanion.insert({
    required String url,
    required Uint8List bytes,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : url = Value(url),
       bytes = Value(bytes),
       fetchedAt = Value(fetchedAt);
  static Insertable<CachedImage> custom({
    Expression<String>? url,
    Expression<Uint8List>? bytes,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (url != null) 'url': url,
      if (bytes != null) 'bytes': bytes,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CachedImagesCompanion copyWith({
    Value<String>? url,
    Value<Uint8List>? bytes,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return CachedImagesCompanion(
      url: url ?? this.url,
      bytes: bytes ?? this.bytes,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (url.present) {
      map['url'] = Variable<String>(url.value);
    }
    if (bytes.present) {
      map['bytes'] = Variable<Uint8List>(bytes.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CachedImagesCompanion(')
          ..write('url: $url, ')
          ..write('bytes: $bytes, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ActivityChecksTable extends ActivityChecks
    with TableInfo<$ActivityChecksTable, ActivityCheck> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ActivityChecksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _waterbodyIdMeta = const VerificationMeta(
    'waterbodyId',
  );
  @override
  late final GeneratedColumn<String> waterbodyId = GeneratedColumn<String>(
    'waterbody_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _speciesMeta = const VerificationMeta(
    'species',
  );
  @override
  late final GeneratedColumn<String> species = GeneratedColumn<String>(
    'species',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelVersionMeta = const VerificationMeta(
    'modelVersion',
  );
  @override
  late final GeneratedColumn<String> modelVersion = GeneratedColumn<String>(
    'model_version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _inputsMeta = const VerificationMeta('inputs');
  @override
  late final GeneratedColumn<String> inputs = GeneratedColumn<String>(
    'inputs',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _predictionMeta = const VerificationMeta(
    'prediction',
  );
  @override
  late final GeneratedColumn<String> prediction = GeneratedColumn<String>(
    'prediction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _observedCountMeta = const VerificationMeta(
    'observedCount',
  );
  @override
  late final GeneratedColumn<int> observedCount = GeneratedColumn<int>(
    'observed_count',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationSecondsMeta = const VerificationMeta(
    'durationSeconds',
  );
  @override
  late final GeneratedColumn<double> durationSeconds = GeneratedColumn<double>(
    'duration_seconds',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reportedAtMeta = const VerificationMeta(
    'reportedAt',
  );
  @override
  late final GeneratedColumn<DateTime> reportedAt = GeneratedColumn<DateTime>(
    'reported_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerId,
    waterbodyId,
    species,
    modelVersion,
    inputs,
    prediction,
    createdAt,
    observedCount,
    durationSeconds,
    reportedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'activity_checks';
  @override
  VerificationContext validateIntegrity(
    Insertable<ActivityCheck> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('waterbody_id')) {
      context.handle(
        _waterbodyIdMeta,
        waterbodyId.isAcceptableOrUnknown(
          data['waterbody_id']!,
          _waterbodyIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_waterbodyIdMeta);
    }
    if (data.containsKey('species')) {
      context.handle(
        _speciesMeta,
        species.isAcceptableOrUnknown(data['species']!, _speciesMeta),
      );
    } else if (isInserting) {
      context.missing(_speciesMeta);
    }
    if (data.containsKey('model_version')) {
      context.handle(
        _modelVersionMeta,
        modelVersion.isAcceptableOrUnknown(
          data['model_version']!,
          _modelVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_modelVersionMeta);
    }
    if (data.containsKey('inputs')) {
      context.handle(
        _inputsMeta,
        inputs.isAcceptableOrUnknown(data['inputs']!, _inputsMeta),
      );
    } else if (isInserting) {
      context.missing(_inputsMeta);
    }
    if (data.containsKey('prediction')) {
      context.handle(
        _predictionMeta,
        prediction.isAcceptableOrUnknown(data['prediction']!, _predictionMeta),
      );
    } else if (isInserting) {
      context.missing(_predictionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('observed_count')) {
      context.handle(
        _observedCountMeta,
        observedCount.isAcceptableOrUnknown(
          data['observed_count']!,
          _observedCountMeta,
        ),
      );
    }
    if (data.containsKey('duration_seconds')) {
      context.handle(
        _durationSecondsMeta,
        durationSeconds.isAcceptableOrUnknown(
          data['duration_seconds']!,
          _durationSecondsMeta,
        ),
      );
    }
    if (data.containsKey('reported_at')) {
      context.handle(
        _reportedAtMeta,
        reportedAt.isAcceptableOrUnknown(data['reported_at']!, _reportedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ActivityCheck map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ActivityCheck(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      waterbodyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}waterbody_id'],
      )!,
      species: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}species'],
      )!,
      modelVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_version'],
      )!,
      inputs: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}inputs'],
      )!,
      prediction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prediction'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      observedCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}observed_count'],
      ),
      durationSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}duration_seconds'],
      ),
      reportedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}reported_at'],
      ),
    );
  }

  @override
  $ActivityChecksTable createAlias(String alias) {
    return $ActivityChecksTable(attachedDatabase, alias);
  }
}

class ActivityCheck extends DataClass implements Insertable<ActivityCheck> {
  final String id;
  final String ownerId;
  final String waterbodyId;
  final String species;
  final String modelVersion;
  final String inputs;
  final String prediction;
  final DateTime createdAt;
  final int? observedCount;
  final double? durationSeconds;
  final DateTime? reportedAt;
  const ActivityCheck({
    required this.id,
    required this.ownerId,
    required this.waterbodyId,
    required this.species,
    required this.modelVersion,
    required this.inputs,
    required this.prediction,
    required this.createdAt,
    this.observedCount,
    this.durationSeconds,
    this.reportedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_id'] = Variable<String>(ownerId);
    map['waterbody_id'] = Variable<String>(waterbodyId);
    map['species'] = Variable<String>(species);
    map['model_version'] = Variable<String>(modelVersion);
    map['inputs'] = Variable<String>(inputs);
    map['prediction'] = Variable<String>(prediction);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || observedCount != null) {
      map['observed_count'] = Variable<int>(observedCount);
    }
    if (!nullToAbsent || durationSeconds != null) {
      map['duration_seconds'] = Variable<double>(durationSeconds);
    }
    if (!nullToAbsent || reportedAt != null) {
      map['reported_at'] = Variable<DateTime>(reportedAt);
    }
    return map;
  }

  ActivityChecksCompanion toCompanion(bool nullToAbsent) {
    return ActivityChecksCompanion(
      id: Value(id),
      ownerId: Value(ownerId),
      waterbodyId: Value(waterbodyId),
      species: Value(species),
      modelVersion: Value(modelVersion),
      inputs: Value(inputs),
      prediction: Value(prediction),
      createdAt: Value(createdAt),
      observedCount: observedCount == null && nullToAbsent
          ? const Value.absent()
          : Value(observedCount),
      durationSeconds: durationSeconds == null && nullToAbsent
          ? const Value.absent()
          : Value(durationSeconds),
      reportedAt: reportedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(reportedAt),
    );
  }

  factory ActivityCheck.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ActivityCheck(
      id: serializer.fromJson<String>(json['id']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      waterbodyId: serializer.fromJson<String>(json['waterbodyId']),
      species: serializer.fromJson<String>(json['species']),
      modelVersion: serializer.fromJson<String>(json['modelVersion']),
      inputs: serializer.fromJson<String>(json['inputs']),
      prediction: serializer.fromJson<String>(json['prediction']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      observedCount: serializer.fromJson<int?>(json['observedCount']),
      durationSeconds: serializer.fromJson<double?>(json['durationSeconds']),
      reportedAt: serializer.fromJson<DateTime?>(json['reportedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerId': serializer.toJson<String>(ownerId),
      'waterbodyId': serializer.toJson<String>(waterbodyId),
      'species': serializer.toJson<String>(species),
      'modelVersion': serializer.toJson<String>(modelVersion),
      'inputs': serializer.toJson<String>(inputs),
      'prediction': serializer.toJson<String>(prediction),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'observedCount': serializer.toJson<int?>(observedCount),
      'durationSeconds': serializer.toJson<double?>(durationSeconds),
      'reportedAt': serializer.toJson<DateTime?>(reportedAt),
    };
  }

  ActivityCheck copyWith({
    String? id,
    String? ownerId,
    String? waterbodyId,
    String? species,
    String? modelVersion,
    String? inputs,
    String? prediction,
    DateTime? createdAt,
    Value<int?> observedCount = const Value.absent(),
    Value<double?> durationSeconds = const Value.absent(),
    Value<DateTime?> reportedAt = const Value.absent(),
  }) => ActivityCheck(
    id: id ?? this.id,
    ownerId: ownerId ?? this.ownerId,
    waterbodyId: waterbodyId ?? this.waterbodyId,
    species: species ?? this.species,
    modelVersion: modelVersion ?? this.modelVersion,
    inputs: inputs ?? this.inputs,
    prediction: prediction ?? this.prediction,
    createdAt: createdAt ?? this.createdAt,
    observedCount: observedCount.present
        ? observedCount.value
        : this.observedCount,
    durationSeconds: durationSeconds.present
        ? durationSeconds.value
        : this.durationSeconds,
    reportedAt: reportedAt.present ? reportedAt.value : this.reportedAt,
  );
  ActivityCheck copyWithCompanion(ActivityChecksCompanion data) {
    return ActivityCheck(
      id: data.id.present ? data.id.value : this.id,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      waterbodyId: data.waterbodyId.present
          ? data.waterbodyId.value
          : this.waterbodyId,
      species: data.species.present ? data.species.value : this.species,
      modelVersion: data.modelVersion.present
          ? data.modelVersion.value
          : this.modelVersion,
      inputs: data.inputs.present ? data.inputs.value : this.inputs,
      prediction: data.prediction.present
          ? data.prediction.value
          : this.prediction,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      observedCount: data.observedCount.present
          ? data.observedCount.value
          : this.observedCount,
      durationSeconds: data.durationSeconds.present
          ? data.durationSeconds.value
          : this.durationSeconds,
      reportedAt: data.reportedAt.present
          ? data.reportedAt.value
          : this.reportedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ActivityCheck(')
          ..write('id: $id, ')
          ..write('ownerId: $ownerId, ')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('species: $species, ')
          ..write('modelVersion: $modelVersion, ')
          ..write('inputs: $inputs, ')
          ..write('prediction: $prediction, ')
          ..write('createdAt: $createdAt, ')
          ..write('observedCount: $observedCount, ')
          ..write('durationSeconds: $durationSeconds, ')
          ..write('reportedAt: $reportedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    ownerId,
    waterbodyId,
    species,
    modelVersion,
    inputs,
    prediction,
    createdAt,
    observedCount,
    durationSeconds,
    reportedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActivityCheck &&
          other.id == this.id &&
          other.ownerId == this.ownerId &&
          other.waterbodyId == this.waterbodyId &&
          other.species == this.species &&
          other.modelVersion == this.modelVersion &&
          other.inputs == this.inputs &&
          other.prediction == this.prediction &&
          other.createdAt == this.createdAt &&
          other.observedCount == this.observedCount &&
          other.durationSeconds == this.durationSeconds &&
          other.reportedAt == this.reportedAt);
}

class ActivityChecksCompanion extends UpdateCompanion<ActivityCheck> {
  final Value<String> id;
  final Value<String> ownerId;
  final Value<String> waterbodyId;
  final Value<String> species;
  final Value<String> modelVersion;
  final Value<String> inputs;
  final Value<String> prediction;
  final Value<DateTime> createdAt;
  final Value<int?> observedCount;
  final Value<double?> durationSeconds;
  final Value<DateTime?> reportedAt;
  final Value<int> rowid;
  const ActivityChecksCompanion({
    this.id = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.waterbodyId = const Value.absent(),
    this.species = const Value.absent(),
    this.modelVersion = const Value.absent(),
    this.inputs = const Value.absent(),
    this.prediction = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.observedCount = const Value.absent(),
    this.durationSeconds = const Value.absent(),
    this.reportedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ActivityChecksCompanion.insert({
    required String id,
    required String ownerId,
    required String waterbodyId,
    required String species,
    required String modelVersion,
    required String inputs,
    required String prediction,
    required DateTime createdAt,
    this.observedCount = const Value.absent(),
    this.durationSeconds = const Value.absent(),
    this.reportedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerId = Value(ownerId),
       waterbodyId = Value(waterbodyId),
       species = Value(species),
       modelVersion = Value(modelVersion),
       inputs = Value(inputs),
       prediction = Value(prediction),
       createdAt = Value(createdAt);
  static Insertable<ActivityCheck> custom({
    Expression<String>? id,
    Expression<String>? ownerId,
    Expression<String>? waterbodyId,
    Expression<String>? species,
    Expression<String>? modelVersion,
    Expression<String>? inputs,
    Expression<String>? prediction,
    Expression<DateTime>? createdAt,
    Expression<int>? observedCount,
    Expression<double>? durationSeconds,
    Expression<DateTime>? reportedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerId != null) 'owner_id': ownerId,
      if (waterbodyId != null) 'waterbody_id': waterbodyId,
      if (species != null) 'species': species,
      if (modelVersion != null) 'model_version': modelVersion,
      if (inputs != null) 'inputs': inputs,
      if (prediction != null) 'prediction': prediction,
      if (createdAt != null) 'created_at': createdAt,
      if (observedCount != null) 'observed_count': observedCount,
      if (durationSeconds != null) 'duration_seconds': durationSeconds,
      if (reportedAt != null) 'reported_at': reportedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ActivityChecksCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerId,
    Value<String>? waterbodyId,
    Value<String>? species,
    Value<String>? modelVersion,
    Value<String>? inputs,
    Value<String>? prediction,
    Value<DateTime>? createdAt,
    Value<int?>? observedCount,
    Value<double?>? durationSeconds,
    Value<DateTime?>? reportedAt,
    Value<int>? rowid,
  }) {
    return ActivityChecksCompanion(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      waterbodyId: waterbodyId ?? this.waterbodyId,
      species: species ?? this.species,
      modelVersion: modelVersion ?? this.modelVersion,
      inputs: inputs ?? this.inputs,
      prediction: prediction ?? this.prediction,
      createdAt: createdAt ?? this.createdAt,
      observedCount: observedCount ?? this.observedCount,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      reportedAt: reportedAt ?? this.reportedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (waterbodyId.present) {
      map['waterbody_id'] = Variable<String>(waterbodyId.value);
    }
    if (species.present) {
      map['species'] = Variable<String>(species.value);
    }
    if (modelVersion.present) {
      map['model_version'] = Variable<String>(modelVersion.value);
    }
    if (inputs.present) {
      map['inputs'] = Variable<String>(inputs.value);
    }
    if (prediction.present) {
      map['prediction'] = Variable<String>(prediction.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (observedCount.present) {
      map['observed_count'] = Variable<int>(observedCount.value);
    }
    if (durationSeconds.present) {
      map['duration_seconds'] = Variable<double>(durationSeconds.value);
    }
    if (reportedAt.present) {
      map['reported_at'] = Variable<DateTime>(reportedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ActivityChecksCompanion(')
          ..write('id: $id, ')
          ..write('ownerId: $ownerId, ')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('species: $species, ')
          ..write('modelVersion: $modelVersion, ')
          ..write('inputs: $inputs, ')
          ..write('prediction: $prediction, ')
          ..write('createdAt: $createdAt, ')
          ..write('observedCount: $observedCount, ')
          ..write('durationSeconds: $durationSeconds, ')
          ..write('reportedAt: $reportedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WaterbodyFishSnapshotsTable extends WaterbodyFishSnapshots
    with TableInfo<$WaterbodyFishSnapshotsTable, WaterbodyFishSnapshot> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WaterbodyFishSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _waterbodyIdMeta = const VerificationMeta(
    'waterbodyId',
  );
  @override
  late final GeneratedColumn<String> waterbodyId = GeneratedColumn<String>(
    'waterbody_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [waterbodyId, payload, fetchedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'waterbody_fish_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<WaterbodyFishSnapshot> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('waterbody_id')) {
      context.handle(
        _waterbodyIdMeta,
        waterbodyId.isAcceptableOrUnknown(
          data['waterbody_id']!,
          _waterbodyIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_waterbodyIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {waterbodyId};
  @override
  WaterbodyFishSnapshot map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WaterbodyFishSnapshot(
      waterbodyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}waterbody_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $WaterbodyFishSnapshotsTable createAlias(String alias) {
    return $WaterbodyFishSnapshotsTable(attachedDatabase, alias);
  }
}

class WaterbodyFishSnapshot extends DataClass
    implements Insertable<WaterbodyFishSnapshot> {
  final String waterbodyId;
  final String payload;
  final DateTime fetchedAt;
  const WaterbodyFishSnapshot({
    required this.waterbodyId,
    required this.payload,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['waterbody_id'] = Variable<String>(waterbodyId);
    map['payload'] = Variable<String>(payload);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  WaterbodyFishSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return WaterbodyFishSnapshotsCompanion(
      waterbodyId: Value(waterbodyId),
      payload: Value(payload),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory WaterbodyFishSnapshot.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WaterbodyFishSnapshot(
      waterbodyId: serializer.fromJson<String>(json['waterbodyId']),
      payload: serializer.fromJson<String>(json['payload']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'waterbodyId': serializer.toJson<String>(waterbodyId),
      'payload': serializer.toJson<String>(payload),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  WaterbodyFishSnapshot copyWith({
    String? waterbodyId,
    String? payload,
    DateTime? fetchedAt,
  }) => WaterbodyFishSnapshot(
    waterbodyId: waterbodyId ?? this.waterbodyId,
    payload: payload ?? this.payload,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  WaterbodyFishSnapshot copyWithCompanion(
    WaterbodyFishSnapshotsCompanion data,
  ) {
    return WaterbodyFishSnapshot(
      waterbodyId: data.waterbodyId.present
          ? data.waterbodyId.value
          : this.waterbodyId,
      payload: data.payload.present ? data.payload.value : this.payload,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WaterbodyFishSnapshot(')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(waterbodyId, payload, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaterbodyFishSnapshot &&
          other.waterbodyId == this.waterbodyId &&
          other.payload == this.payload &&
          other.fetchedAt == this.fetchedAt);
}

class WaterbodyFishSnapshotsCompanion
    extends UpdateCompanion<WaterbodyFishSnapshot> {
  final Value<String> waterbodyId;
  final Value<String> payload;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const WaterbodyFishSnapshotsCompanion({
    this.waterbodyId = const Value.absent(),
    this.payload = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WaterbodyFishSnapshotsCompanion.insert({
    required String waterbodyId,
    required String payload,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : waterbodyId = Value(waterbodyId),
       payload = Value(payload),
       fetchedAt = Value(fetchedAt);
  static Insertable<WaterbodyFishSnapshot> custom({
    Expression<String>? waterbodyId,
    Expression<String>? payload,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (waterbodyId != null) 'waterbody_id': waterbodyId,
      if (payload != null) 'payload': payload,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WaterbodyFishSnapshotsCompanion copyWith({
    Value<String>? waterbodyId,
    Value<String>? payload,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return WaterbodyFishSnapshotsCompanion(
      waterbodyId: waterbodyId ?? this.waterbodyId,
      payload: payload ?? this.payload,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (waterbodyId.present) {
      map['waterbody_id'] = Variable<String>(waterbodyId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WaterbodyFishSnapshotsCompanion(')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RecommendationSnapshotsTable extends RecommendationSnapshots
    with TableInfo<$RecommendationSnapshotsTable, RecommendationSnapshotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecommendationSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scopeKeyMeta = const VerificationMeta(
    'scopeKey',
  );
  @override
  late final GeneratedColumn<String> scopeKey = GeneratedColumn<String>(
    'scope_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isCurrentMeta = const VerificationMeta(
    'isCurrent',
  );
  @override
  late final GeneratedColumn<bool> isCurrent = GeneratedColumn<bool>(
    'is_current',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_current" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    userId,
    scopeKey,
    payload,
    isCurrent,
    checkedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recommendation_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecommendationSnapshotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('scope_key')) {
      context.handle(
        _scopeKeyMeta,
        scopeKey.isAcceptableOrUnknown(data['scope_key']!, _scopeKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeKeyMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    }
    if (data.containsKey('is_current')) {
      context.handle(
        _isCurrentMeta,
        isCurrent.isAcceptableOrUnknown(data['is_current']!, _isCurrentMeta),
      );
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId, scopeKey};
  @override
  RecommendationSnapshotRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecommendationSnapshotRow(
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      scopeKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope_key'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      ),
      isCurrent: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_current'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $RecommendationSnapshotsTable createAlias(String alias) {
    return $RecommendationSnapshotsTable(attachedDatabase, alias);
  }
}

class RecommendationSnapshotRow extends DataClass
    implements Insertable<RecommendationSnapshotRow> {
  final String userId;
  final String scopeKey;
  final String? payload;
  final bool isCurrent;
  final DateTime checkedAt;
  const RecommendationSnapshotRow({
    required this.userId,
    required this.scopeKey,
    this.payload,
    required this.isCurrent,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['scope_key'] = Variable<String>(scopeKey);
    if (!nullToAbsent || payload != null) {
      map['payload'] = Variable<String>(payload);
    }
    map['is_current'] = Variable<bool>(isCurrent);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  RecommendationSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return RecommendationSnapshotsCompanion(
      userId: Value(userId),
      scopeKey: Value(scopeKey),
      payload: payload == null && nullToAbsent
          ? const Value.absent()
          : Value(payload),
      isCurrent: Value(isCurrent),
      checkedAt: Value(checkedAt),
    );
  }

  factory RecommendationSnapshotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecommendationSnapshotRow(
      userId: serializer.fromJson<String>(json['userId']),
      scopeKey: serializer.fromJson<String>(json['scopeKey']),
      payload: serializer.fromJson<String?>(json['payload']),
      isCurrent: serializer.fromJson<bool>(json['isCurrent']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'userId': serializer.toJson<String>(userId),
      'scopeKey': serializer.toJson<String>(scopeKey),
      'payload': serializer.toJson<String?>(payload),
      'isCurrent': serializer.toJson<bool>(isCurrent),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  RecommendationSnapshotRow copyWith({
    String? userId,
    String? scopeKey,
    Value<String?> payload = const Value.absent(),
    bool? isCurrent,
    DateTime? checkedAt,
  }) => RecommendationSnapshotRow(
    userId: userId ?? this.userId,
    scopeKey: scopeKey ?? this.scopeKey,
    payload: payload.present ? payload.value : this.payload,
    isCurrent: isCurrent ?? this.isCurrent,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  RecommendationSnapshotRow copyWithCompanion(
    RecommendationSnapshotsCompanion data,
  ) {
    return RecommendationSnapshotRow(
      userId: data.userId.present ? data.userId.value : this.userId,
      scopeKey: data.scopeKey.present ? data.scopeKey.value : this.scopeKey,
      payload: data.payload.present ? data.payload.value : this.payload,
      isCurrent: data.isCurrent.present ? data.isCurrent.value : this.isCurrent,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecommendationSnapshotRow(')
          ..write('userId: $userId, ')
          ..write('scopeKey: $scopeKey, ')
          ..write('payload: $payload, ')
          ..write('isCurrent: $isCurrent, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(userId, scopeKey, payload, isCurrent, checkedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecommendationSnapshotRow &&
          other.userId == this.userId &&
          other.scopeKey == this.scopeKey &&
          other.payload == this.payload &&
          other.isCurrent == this.isCurrent &&
          other.checkedAt == this.checkedAt);
}

class RecommendationSnapshotsCompanion
    extends UpdateCompanion<RecommendationSnapshotRow> {
  final Value<String> userId;
  final Value<String> scopeKey;
  final Value<String?> payload;
  final Value<bool> isCurrent;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const RecommendationSnapshotsCompanion({
    this.userId = const Value.absent(),
    this.scopeKey = const Value.absent(),
    this.payload = const Value.absent(),
    this.isCurrent = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecommendationSnapshotsCompanion.insert({
    required String userId,
    required String scopeKey,
    this.payload = const Value.absent(),
    this.isCurrent = const Value.absent(),
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : userId = Value(userId),
       scopeKey = Value(scopeKey),
       checkedAt = Value(checkedAt);
  static Insertable<RecommendationSnapshotRow> custom({
    Expression<String>? userId,
    Expression<String>? scopeKey,
    Expression<String>? payload,
    Expression<bool>? isCurrent,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (scopeKey != null) 'scope_key': scopeKey,
      if (payload != null) 'payload': payload,
      if (isCurrent != null) 'is_current': isCurrent,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecommendationSnapshotsCompanion copyWith({
    Value<String>? userId,
    Value<String>? scopeKey,
    Value<String?>? payload,
    Value<bool>? isCurrent,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return RecommendationSnapshotsCompanion(
      userId: userId ?? this.userId,
      scopeKey: scopeKey ?? this.scopeKey,
      payload: payload ?? this.payload,
      isCurrent: isCurrent ?? this.isCurrent,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (scopeKey.present) {
      map['scope_key'] = Variable<String>(scopeKey.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (isCurrent.present) {
      map['is_current'] = Variable<bool>(isCurrent.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecommendationSnapshotsCompanion(')
          ..write('userId: $userId, ')
          ..write('scopeKey: $scopeKey, ')
          ..write('payload: $payload, ')
          ..write('isCurrent: $isCurrent, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RecommendationRequestsTable extends RecommendationRequests
    with TableInfo<$RecommendationRequestsTable, RecommendationRequestRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecommendationRequestsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scopeKeyMeta = const VerificationMeta(
    'scopeKey',
  );
  @override
  late final GeneratedColumn<String> scopeKey = GeneratedColumn<String>(
    'scope_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requestKeyMeta = const VerificationMeta(
    'requestKey',
  );
  @override
  late final GeneratedColumn<String> requestKey = GeneratedColumn<String>(
    'request_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationIdMeta = const VerificationMeta(
    'operationId',
  );
  @override
  late final GeneratedColumn<String> operationId = GeneratedColumn<String>(
    'operation_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<
    RecommendationRequestPhase,
    String
  >
  phase =
      GeneratedColumn<String>(
        'phase',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<RecommendationRequestPhase>(
        $RecommendationRequestsTable.$converterphase,
      );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _quotaUnitsMeta = const VerificationMeta(
    'quotaUnits',
  );
  @override
  late final GeneratedColumn<int> quotaUnits = GeneratedColumn<int>(
    'quota_units',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    userId,
    scopeKey,
    requestKey,
    operationId,
    phase,
    errorCode,
    quotaUnits,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recommendation_requests';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecommendationRequestRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('scope_key')) {
      context.handle(
        _scopeKeyMeta,
        scopeKey.isAcceptableOrUnknown(data['scope_key']!, _scopeKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeKeyMeta);
    }
    if (data.containsKey('request_key')) {
      context.handle(
        _requestKeyMeta,
        requestKey.isAcceptableOrUnknown(data['request_key']!, _requestKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_requestKeyMeta);
    }
    if (data.containsKey('operation_id')) {
      context.handle(
        _operationIdMeta,
        operationId.isAcceptableOrUnknown(
          data['operation_id']!,
          _operationIdMeta,
        ),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('quota_units')) {
      context.handle(
        _quotaUnitsMeta,
        quotaUnits.isAcceptableOrUnknown(data['quota_units']!, _quotaUnitsMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId, scopeKey};
  @override
  RecommendationRequestRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecommendationRequestRow(
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      scopeKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope_key'],
      )!,
      requestKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request_key'],
      )!,
      operationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation_id'],
      ),
      phase: $RecommendationRequestsTable.$converterphase.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}phase'],
        )!,
      ),
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      quotaUnits: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}quota_units'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $RecommendationRequestsTable createAlias(String alias) {
    return $RecommendationRequestsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<RecommendationRequestPhase, String, String>
  $converterphase = const EnumNameConverter<RecommendationRequestPhase>(
    RecommendationRequestPhase.values,
  );
}

class RecommendationRequestRow extends DataClass
    implements Insertable<RecommendationRequestRow> {
  final String userId;
  final String scopeKey;
  final String requestKey;
  final String? operationId;
  final RecommendationRequestPhase phase;
  final String? errorCode;
  final int? quotaUnits;
  final DateTime updatedAt;
  const RecommendationRequestRow({
    required this.userId,
    required this.scopeKey,
    required this.requestKey,
    this.operationId,
    required this.phase,
    this.errorCode,
    this.quotaUnits,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['scope_key'] = Variable<String>(scopeKey);
    map['request_key'] = Variable<String>(requestKey);
    if (!nullToAbsent || operationId != null) {
      map['operation_id'] = Variable<String>(operationId);
    }
    {
      map['phase'] = Variable<String>(
        $RecommendationRequestsTable.$converterphase.toSql(phase),
      );
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    if (!nullToAbsent || quotaUnits != null) {
      map['quota_units'] = Variable<int>(quotaUnits);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  RecommendationRequestsCompanion toCompanion(bool nullToAbsent) {
    return RecommendationRequestsCompanion(
      userId: Value(userId),
      scopeKey: Value(scopeKey),
      requestKey: Value(requestKey),
      operationId: operationId == null && nullToAbsent
          ? const Value.absent()
          : Value(operationId),
      phase: Value(phase),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      quotaUnits: quotaUnits == null && nullToAbsent
          ? const Value.absent()
          : Value(quotaUnits),
      updatedAt: Value(updatedAt),
    );
  }

  factory RecommendationRequestRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecommendationRequestRow(
      userId: serializer.fromJson<String>(json['userId']),
      scopeKey: serializer.fromJson<String>(json['scopeKey']),
      requestKey: serializer.fromJson<String>(json['requestKey']),
      operationId: serializer.fromJson<String?>(json['operationId']),
      phase: $RecommendationRequestsTable.$converterphase.fromJson(
        serializer.fromJson<String>(json['phase']),
      ),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      quotaUnits: serializer.fromJson<int?>(json['quotaUnits']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'userId': serializer.toJson<String>(userId),
      'scopeKey': serializer.toJson<String>(scopeKey),
      'requestKey': serializer.toJson<String>(requestKey),
      'operationId': serializer.toJson<String?>(operationId),
      'phase': serializer.toJson<String>(
        $RecommendationRequestsTable.$converterphase.toJson(phase),
      ),
      'errorCode': serializer.toJson<String?>(errorCode),
      'quotaUnits': serializer.toJson<int?>(quotaUnits),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  RecommendationRequestRow copyWith({
    String? userId,
    String? scopeKey,
    String? requestKey,
    Value<String?> operationId = const Value.absent(),
    RecommendationRequestPhase? phase,
    Value<String?> errorCode = const Value.absent(),
    Value<int?> quotaUnits = const Value.absent(),
    DateTime? updatedAt,
  }) => RecommendationRequestRow(
    userId: userId ?? this.userId,
    scopeKey: scopeKey ?? this.scopeKey,
    requestKey: requestKey ?? this.requestKey,
    operationId: operationId.present ? operationId.value : this.operationId,
    phase: phase ?? this.phase,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    quotaUnits: quotaUnits.present ? quotaUnits.value : this.quotaUnits,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  RecommendationRequestRow copyWithCompanion(
    RecommendationRequestsCompanion data,
  ) {
    return RecommendationRequestRow(
      userId: data.userId.present ? data.userId.value : this.userId,
      scopeKey: data.scopeKey.present ? data.scopeKey.value : this.scopeKey,
      requestKey: data.requestKey.present
          ? data.requestKey.value
          : this.requestKey,
      operationId: data.operationId.present
          ? data.operationId.value
          : this.operationId,
      phase: data.phase.present ? data.phase.value : this.phase,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      quotaUnits: data.quotaUnits.present
          ? data.quotaUnits.value
          : this.quotaUnits,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecommendationRequestRow(')
          ..write('userId: $userId, ')
          ..write('scopeKey: $scopeKey, ')
          ..write('requestKey: $requestKey, ')
          ..write('operationId: $operationId, ')
          ..write('phase: $phase, ')
          ..write('errorCode: $errorCode, ')
          ..write('quotaUnits: $quotaUnits, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    userId,
    scopeKey,
    requestKey,
    operationId,
    phase,
    errorCode,
    quotaUnits,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecommendationRequestRow &&
          other.userId == this.userId &&
          other.scopeKey == this.scopeKey &&
          other.requestKey == this.requestKey &&
          other.operationId == this.operationId &&
          other.phase == this.phase &&
          other.errorCode == this.errorCode &&
          other.quotaUnits == this.quotaUnits &&
          other.updatedAt == this.updatedAt);
}

class RecommendationRequestsCompanion
    extends UpdateCompanion<RecommendationRequestRow> {
  final Value<String> userId;
  final Value<String> scopeKey;
  final Value<String> requestKey;
  final Value<String?> operationId;
  final Value<RecommendationRequestPhase> phase;
  final Value<String?> errorCode;
  final Value<int?> quotaUnits;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const RecommendationRequestsCompanion({
    this.userId = const Value.absent(),
    this.scopeKey = const Value.absent(),
    this.requestKey = const Value.absent(),
    this.operationId = const Value.absent(),
    this.phase = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.quotaUnits = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecommendationRequestsCompanion.insert({
    required String userId,
    required String scopeKey,
    required String requestKey,
    this.operationId = const Value.absent(),
    required RecommendationRequestPhase phase,
    this.errorCode = const Value.absent(),
    this.quotaUnits = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : userId = Value(userId),
       scopeKey = Value(scopeKey),
       requestKey = Value(requestKey),
       phase = Value(phase),
       updatedAt = Value(updatedAt);
  static Insertable<RecommendationRequestRow> custom({
    Expression<String>? userId,
    Expression<String>? scopeKey,
    Expression<String>? requestKey,
    Expression<String>? operationId,
    Expression<String>? phase,
    Expression<String>? errorCode,
    Expression<int>? quotaUnits,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (scopeKey != null) 'scope_key': scopeKey,
      if (requestKey != null) 'request_key': requestKey,
      if (operationId != null) 'operation_id': operationId,
      if (phase != null) 'phase': phase,
      if (errorCode != null) 'error_code': errorCode,
      if (quotaUnits != null) 'quota_units': quotaUnits,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecommendationRequestsCompanion copyWith({
    Value<String>? userId,
    Value<String>? scopeKey,
    Value<String>? requestKey,
    Value<String?>? operationId,
    Value<RecommendationRequestPhase>? phase,
    Value<String?>? errorCode,
    Value<int?>? quotaUnits,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return RecommendationRequestsCompanion(
      userId: userId ?? this.userId,
      scopeKey: scopeKey ?? this.scopeKey,
      requestKey: requestKey ?? this.requestKey,
      operationId: operationId ?? this.operationId,
      phase: phase ?? this.phase,
      errorCode: errorCode ?? this.errorCode,
      quotaUnits: quotaUnits ?? this.quotaUnits,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (scopeKey.present) {
      map['scope_key'] = Variable<String>(scopeKey.value);
    }
    if (requestKey.present) {
      map['request_key'] = Variable<String>(requestKey.value);
    }
    if (operationId.present) {
      map['operation_id'] = Variable<String>(operationId.value);
    }
    if (phase.present) {
      map['phase'] = Variable<String>(
        $RecommendationRequestsTable.$converterphase.toSql(phase.value),
      );
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (quotaUnits.present) {
      map['quota_units'] = Variable<int>(quotaUnits.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecommendationRequestsCompanion(')
          ..write('userId: $userId, ')
          ..write('scopeKey: $scopeKey, ')
          ..write('requestKey: $requestKey, ')
          ..write('operationId: $operationId, ')
          ..write('phase: $phase, ')
          ..write('errorCode: $errorCode, ')
          ..write('quotaUnits: $quotaUnits, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WaterbodyTravelSnapshotsTable extends WaterbodyTravelSnapshots
    with TableInfo<$WaterbodyTravelSnapshotsTable, WaterbodyTravelSnapshotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WaterbodyTravelSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contextKeyMeta = const VerificationMeta(
    'contextKey',
  );
  @override
  late final GeneratedColumn<String> contextKey = GeneratedColumn<String>(
    'context_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _waterbodyIdMeta = const VerificationMeta(
    'waterbodyId',
  );
  @override
  late final GeneratedColumn<String> waterbodyId = GeneratedColumn<String>(
    'waterbody_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    contextKey,
    waterbodyId,
    payload,
    fetchedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'waterbody_travel_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<WaterbodyTravelSnapshotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('context_key')) {
      context.handle(
        _contextKeyMeta,
        contextKey.isAcceptableOrUnknown(data['context_key']!, _contextKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_contextKeyMeta);
    }
    if (data.containsKey('waterbody_id')) {
      context.handle(
        _waterbodyIdMeta,
        waterbodyId.isAcceptableOrUnknown(
          data['waterbody_id']!,
          _waterbodyIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_waterbodyIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, contextKey};
  @override
  WaterbodyTravelSnapshotRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WaterbodyTravelSnapshotRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      contextKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}context_key'],
      )!,
      waterbodyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}waterbody_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $WaterbodyTravelSnapshotsTable createAlias(String alias) {
    return $WaterbodyTravelSnapshotsTable(attachedDatabase, alias);
  }
}

class WaterbodyTravelSnapshotRow extends DataClass
    implements Insertable<WaterbodyTravelSnapshotRow> {
  final String ownerId;
  final String contextKey;
  final String waterbodyId;
  final String payload;
  final DateTime fetchedAt;
  const WaterbodyTravelSnapshotRow({
    required this.ownerId,
    required this.contextKey,
    required this.waterbodyId,
    required this.payload,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['context_key'] = Variable<String>(contextKey);
    map['waterbody_id'] = Variable<String>(waterbodyId);
    map['payload'] = Variable<String>(payload);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  WaterbodyTravelSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return WaterbodyTravelSnapshotsCompanion(
      ownerId: Value(ownerId),
      contextKey: Value(contextKey),
      waterbodyId: Value(waterbodyId),
      payload: Value(payload),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory WaterbodyTravelSnapshotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WaterbodyTravelSnapshotRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      contextKey: serializer.fromJson<String>(json['contextKey']),
      waterbodyId: serializer.fromJson<String>(json['waterbodyId']),
      payload: serializer.fromJson<String>(json['payload']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'contextKey': serializer.toJson<String>(contextKey),
      'waterbodyId': serializer.toJson<String>(waterbodyId),
      'payload': serializer.toJson<String>(payload),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  WaterbodyTravelSnapshotRow copyWith({
    String? ownerId,
    String? contextKey,
    String? waterbodyId,
    String? payload,
    DateTime? fetchedAt,
  }) => WaterbodyTravelSnapshotRow(
    ownerId: ownerId ?? this.ownerId,
    contextKey: contextKey ?? this.contextKey,
    waterbodyId: waterbodyId ?? this.waterbodyId,
    payload: payload ?? this.payload,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  WaterbodyTravelSnapshotRow copyWithCompanion(
    WaterbodyTravelSnapshotsCompanion data,
  ) {
    return WaterbodyTravelSnapshotRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      contextKey: data.contextKey.present
          ? data.contextKey.value
          : this.contextKey,
      waterbodyId: data.waterbodyId.present
          ? data.waterbodyId.value
          : this.waterbodyId,
      payload: data.payload.present ? data.payload.value : this.payload,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WaterbodyTravelSnapshotRow(')
          ..write('ownerId: $ownerId, ')
          ..write('contextKey: $contextKey, ')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerId, contextKey, waterbodyId, payload, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaterbodyTravelSnapshotRow &&
          other.ownerId == this.ownerId &&
          other.contextKey == this.contextKey &&
          other.waterbodyId == this.waterbodyId &&
          other.payload == this.payload &&
          other.fetchedAt == this.fetchedAt);
}

class WaterbodyTravelSnapshotsCompanion
    extends UpdateCompanion<WaterbodyTravelSnapshotRow> {
  final Value<String> ownerId;
  final Value<String> contextKey;
  final Value<String> waterbodyId;
  final Value<String> payload;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const WaterbodyTravelSnapshotsCompanion({
    this.ownerId = const Value.absent(),
    this.contextKey = const Value.absent(),
    this.waterbodyId = const Value.absent(),
    this.payload = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WaterbodyTravelSnapshotsCompanion.insert({
    required String ownerId,
    required String contextKey,
    required String waterbodyId,
    required String payload,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       contextKey = Value(contextKey),
       waterbodyId = Value(waterbodyId),
       payload = Value(payload),
       fetchedAt = Value(fetchedAt);
  static Insertable<WaterbodyTravelSnapshotRow> custom({
    Expression<String>? ownerId,
    Expression<String>? contextKey,
    Expression<String>? waterbodyId,
    Expression<String>? payload,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (contextKey != null) 'context_key': contextKey,
      if (waterbodyId != null) 'waterbody_id': waterbodyId,
      if (payload != null) 'payload': payload,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WaterbodyTravelSnapshotsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? contextKey,
    Value<String>? waterbodyId,
    Value<String>? payload,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return WaterbodyTravelSnapshotsCompanion(
      ownerId: ownerId ?? this.ownerId,
      contextKey: contextKey ?? this.contextKey,
      waterbodyId: waterbodyId ?? this.waterbodyId,
      payload: payload ?? this.payload,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (contextKey.present) {
      map['context_key'] = Variable<String>(contextKey.value);
    }
    if (waterbodyId.present) {
      map['waterbody_id'] = Variable<String>(waterbodyId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WaterbodyTravelSnapshotsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('contextKey: $contextKey, ')
          ..write('waterbodyId: $waterbodyId, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TripDraftsTable extends TripDrafts
    with TableInfo<$TripDraftsTable, TripDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TripDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    id,
    payload,
    version,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'trip_drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<TripDraftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  TripDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TripDraftRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TripDraftsTable createAlias(String alias) {
    return $TripDraftsTable(attachedDatabase, alias);
  }
}

class TripDraftRow extends DataClass implements Insertable<TripDraftRow> {
  final String ownerId;
  final String id;
  final String payload;
  final int? version;
  final DateTime updatedAt;
  const TripDraftRow({
    required this.ownerId,
    required this.id,
    required this.payload,
    this.version,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    if (!nullToAbsent || version != null) {
      map['version'] = Variable<int>(version);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TripDraftsCompanion toCompanion(bool nullToAbsent) {
    return TripDraftsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      payload: Value(payload),
      version: version == null && nullToAbsent
          ? const Value.absent()
          : Value(version),
      updatedAt: Value(updatedAt),
    );
  }

  factory TripDraftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TripDraftRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      version: serializer.fromJson<int?>(json['version']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'version': serializer.toJson<int?>(version),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  TripDraftRow copyWith({
    String? ownerId,
    String? id,
    String? payload,
    Value<int?> version = const Value.absent(),
    DateTime? updatedAt,
  }) => TripDraftRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    version: version.present ? version.value : this.version,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TripDraftRow copyWithCompanion(TripDraftsCompanion data) {
    return TripDraftRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      version: data.version.present ? data.version.value : this.version,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TripDraftRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, id, payload, version, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TripDraftRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.version == this.version &&
          other.updatedAt == this.updatedAt);
}

class TripDraftsCompanion extends UpdateCompanion<TripDraftRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> payload;
  final Value<int?> version;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const TripDraftsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.version = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TripDraftsCompanion.insert({
    required String ownerId,
    required String id,
    required String payload,
    this.version = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<TripDraftRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<int>? version,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (version != null) 'version': version,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TripDraftsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? payload,
    Value<int?>? version,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return TripDraftsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TripDraftsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TripFactSnapshotsTable extends TripFactSnapshots
    with TableInfo<$TripFactSnapshotsTable, TripFactSnapshotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TripFactSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tripIdMeta = const VerificationMeta('tripId');
  @override
  late final GeneratedColumn<String> tripId = GeneratedColumn<String>(
    'trip_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contextKeyMeta = const VerificationMeta(
    'contextKey',
  );
  @override
  late final GeneratedColumn<String> contextKey = GeneratedColumn<String>(
    'context_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    tripId,
    contextKey,
    payload,
    fetchedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'trip_fact_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<TripFactSnapshotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('trip_id')) {
      context.handle(
        _tripIdMeta,
        tripId.isAcceptableOrUnknown(data['trip_id']!, _tripIdMeta),
      );
    } else if (isInserting) {
      context.missing(_tripIdMeta);
    }
    if (data.containsKey('context_key')) {
      context.handle(
        _contextKeyMeta,
        contextKey.isAcceptableOrUnknown(data['context_key']!, _contextKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_contextKeyMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, tripId, contextKey};
  @override
  TripFactSnapshotRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TripFactSnapshotRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      tripId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}trip_id'],
      )!,
      contextKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}context_key'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $TripFactSnapshotsTable createAlias(String alias) {
    return $TripFactSnapshotsTable(attachedDatabase, alias);
  }
}

class TripFactSnapshotRow extends DataClass
    implements Insertable<TripFactSnapshotRow> {
  final String ownerId;
  final String tripId;
  final String contextKey;
  final String payload;
  final DateTime fetchedAt;
  const TripFactSnapshotRow({
    required this.ownerId,
    required this.tripId,
    required this.contextKey,
    required this.payload,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['trip_id'] = Variable<String>(tripId);
    map['context_key'] = Variable<String>(contextKey);
    map['payload'] = Variable<String>(payload);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  TripFactSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return TripFactSnapshotsCompanion(
      ownerId: Value(ownerId),
      tripId: Value(tripId),
      contextKey: Value(contextKey),
      payload: Value(payload),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory TripFactSnapshotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TripFactSnapshotRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      tripId: serializer.fromJson<String>(json['tripId']),
      contextKey: serializer.fromJson<String>(json['contextKey']),
      payload: serializer.fromJson<String>(json['payload']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'tripId': serializer.toJson<String>(tripId),
      'contextKey': serializer.toJson<String>(contextKey),
      'payload': serializer.toJson<String>(payload),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  TripFactSnapshotRow copyWith({
    String? ownerId,
    String? tripId,
    String? contextKey,
    String? payload,
    DateTime? fetchedAt,
  }) => TripFactSnapshotRow(
    ownerId: ownerId ?? this.ownerId,
    tripId: tripId ?? this.tripId,
    contextKey: contextKey ?? this.contextKey,
    payload: payload ?? this.payload,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  TripFactSnapshotRow copyWithCompanion(TripFactSnapshotsCompanion data) {
    return TripFactSnapshotRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      tripId: data.tripId.present ? data.tripId.value : this.tripId,
      contextKey: data.contextKey.present
          ? data.contextKey.value
          : this.contextKey,
      payload: data.payload.present ? data.payload.value : this.payload,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TripFactSnapshotRow(')
          ..write('ownerId: $ownerId, ')
          ..write('tripId: $tripId, ')
          ..write('contextKey: $contextKey, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerId, tripId, contextKey, payload, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TripFactSnapshotRow &&
          other.ownerId == this.ownerId &&
          other.tripId == this.tripId &&
          other.contextKey == this.contextKey &&
          other.payload == this.payload &&
          other.fetchedAt == this.fetchedAt);
}

class TripFactSnapshotsCompanion extends UpdateCompanion<TripFactSnapshotRow> {
  final Value<String> ownerId;
  final Value<String> tripId;
  final Value<String> contextKey;
  final Value<String> payload;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const TripFactSnapshotsCompanion({
    this.ownerId = const Value.absent(),
    this.tripId = const Value.absent(),
    this.contextKey = const Value.absent(),
    this.payload = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TripFactSnapshotsCompanion.insert({
    required String ownerId,
    required String tripId,
    required String contextKey,
    required String payload,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       tripId = Value(tripId),
       contextKey = Value(contextKey),
       payload = Value(payload),
       fetchedAt = Value(fetchedAt);
  static Insertable<TripFactSnapshotRow> custom({
    Expression<String>? ownerId,
    Expression<String>? tripId,
    Expression<String>? contextKey,
    Expression<String>? payload,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (tripId != null) 'trip_id': tripId,
      if (contextKey != null) 'context_key': contextKey,
      if (payload != null) 'payload': payload,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TripFactSnapshotsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? tripId,
    Value<String>? contextKey,
    Value<String>? payload,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return TripFactSnapshotsCompanion(
      ownerId: ownerId ?? this.ownerId,
      tripId: tripId ?? this.tripId,
      contextKey: contextKey ?? this.contextKey,
      payload: payload ?? this.payload,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (tripId.present) {
      map['trip_id'] = Variable<String>(tripId.value);
    }
    if (contextKey.present) {
      map['context_key'] = Variable<String>(contextKey.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TripFactSnapshotsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('tripId: $tripId, ')
          ..write('contextKey: $contextKey, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TackleItemsTable extends TackleItems
    with TableInfo<$TackleItemsTable, TackleItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TackleItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    id,
    payload,
    version,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tackle_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<TackleItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  TackleItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TackleItemRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TackleItemsTable createAlias(String alias) {
    return $TackleItemsTable(attachedDatabase, alias);
  }
}

class TackleItemRow extends DataClass implements Insertable<TackleItemRow> {
  final String ownerId;
  final String id;
  final String payload;
  final int? version;
  final DateTime updatedAt;
  const TackleItemRow({
    required this.ownerId,
    required this.id,
    required this.payload,
    this.version,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    if (!nullToAbsent || version != null) {
      map['version'] = Variable<int>(version);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TackleItemsCompanion toCompanion(bool nullToAbsent) {
    return TackleItemsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      payload: Value(payload),
      version: version == null && nullToAbsent
          ? const Value.absent()
          : Value(version),
      updatedAt: Value(updatedAt),
    );
  }

  factory TackleItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TackleItemRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      version: serializer.fromJson<int?>(json['version']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'version': serializer.toJson<int?>(version),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  TackleItemRow copyWith({
    String? ownerId,
    String? id,
    String? payload,
    Value<int?> version = const Value.absent(),
    DateTime? updatedAt,
  }) => TackleItemRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    version: version.present ? version.value : this.version,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TackleItemRow copyWithCompanion(TackleItemsCompanion data) {
    return TackleItemRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      version: data.version.present ? data.version.value : this.version,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TackleItemRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, id, payload, version, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TackleItemRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.version == this.version &&
          other.updatedAt == this.updatedAt);
}

class TackleItemsCompanion extends UpdateCompanion<TackleItemRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> payload;
  final Value<int?> version;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const TackleItemsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.version = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TackleItemsCompanion.insert({
    required String ownerId,
    required String id,
    required String payload,
    this.version = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<TackleItemRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<int>? version,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (version != null) 'version': version,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TackleItemsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? payload,
    Value<int?>? version,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return TackleItemsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TackleItemsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TackleMediaIntentsTable extends TackleMediaIntents
    with TableInfo<$TackleMediaIntentsTable, TackleMediaIntentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TackleMediaIntentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tackleIdMeta = const VerificationMeta(
    'tackleId',
  );
  @override
  late final GeneratedColumn<String> tackleId = GeneratedColumn<String>(
    'tackle_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _photoIdsMeta = const VerificationMeta(
    'photoIds',
  );
  @override
  late final GeneratedColumn<String> photoIds = GeneratedColumn<String>(
    'photo_ids',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerId,
    tackleId,
    action,
    photoIds,
    payload,
    state,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tackle_media_intents';
  @override
  VerificationContext validateIntegrity(
    Insertable<TackleMediaIntentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('tackle_id')) {
      context.handle(
        _tackleIdMeta,
        tackleId.isAcceptableOrUnknown(data['tackle_id']!, _tackleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_tackleIdMeta);
    }
    if (data.containsKey('action')) {
      context.handle(
        _actionMeta,
        action.isAcceptableOrUnknown(data['action']!, _actionMeta),
      );
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('photo_ids')) {
      context.handle(
        _photoIdsMeta,
        photoIds.isAcceptableOrUnknown(data['photo_ids']!, _photoIdsMeta),
      );
    } else if (isInserting) {
      context.missing(_photoIdsMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TackleMediaIntentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TackleMediaIntentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      tackleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tackle_id'],
      )!,
      action: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action'],
      )!,
      photoIds: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}photo_ids'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $TackleMediaIntentsTable createAlias(String alias) {
    return $TackleMediaIntentsTable(attachedDatabase, alias);
  }
}

class TackleMediaIntentRow extends DataClass
    implements Insertable<TackleMediaIntentRow> {
  final String id;
  final String ownerId;
  final String tackleId;
  final String action;
  final String photoIds;
  final String payload;
  final String state;
  final DateTime createdAt;
  const TackleMediaIntentRow({
    required this.id,
    required this.ownerId,
    required this.tackleId,
    required this.action,
    required this.photoIds,
    required this.payload,
    required this.state,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_id'] = Variable<String>(ownerId);
    map['tackle_id'] = Variable<String>(tackleId);
    map['action'] = Variable<String>(action);
    map['photo_ids'] = Variable<String>(photoIds);
    map['payload'] = Variable<String>(payload);
    map['state'] = Variable<String>(state);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  TackleMediaIntentsCompanion toCompanion(bool nullToAbsent) {
    return TackleMediaIntentsCompanion(
      id: Value(id),
      ownerId: Value(ownerId),
      tackleId: Value(tackleId),
      action: Value(action),
      photoIds: Value(photoIds),
      payload: Value(payload),
      state: Value(state),
      createdAt: Value(createdAt),
    );
  }

  factory TackleMediaIntentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TackleMediaIntentRow(
      id: serializer.fromJson<String>(json['id']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      tackleId: serializer.fromJson<String>(json['tackleId']),
      action: serializer.fromJson<String>(json['action']),
      photoIds: serializer.fromJson<String>(json['photoIds']),
      payload: serializer.fromJson<String>(json['payload']),
      state: serializer.fromJson<String>(json['state']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerId': serializer.toJson<String>(ownerId),
      'tackleId': serializer.toJson<String>(tackleId),
      'action': serializer.toJson<String>(action),
      'photoIds': serializer.toJson<String>(photoIds),
      'payload': serializer.toJson<String>(payload),
      'state': serializer.toJson<String>(state),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  TackleMediaIntentRow copyWith({
    String? id,
    String? ownerId,
    String? tackleId,
    String? action,
    String? photoIds,
    String? payload,
    String? state,
    DateTime? createdAt,
  }) => TackleMediaIntentRow(
    id: id ?? this.id,
    ownerId: ownerId ?? this.ownerId,
    tackleId: tackleId ?? this.tackleId,
    action: action ?? this.action,
    photoIds: photoIds ?? this.photoIds,
    payload: payload ?? this.payload,
    state: state ?? this.state,
    createdAt: createdAt ?? this.createdAt,
  );
  TackleMediaIntentRow copyWithCompanion(TackleMediaIntentsCompanion data) {
    return TackleMediaIntentRow(
      id: data.id.present ? data.id.value : this.id,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      tackleId: data.tackleId.present ? data.tackleId.value : this.tackleId,
      action: data.action.present ? data.action.value : this.action,
      photoIds: data.photoIds.present ? data.photoIds.value : this.photoIds,
      payload: data.payload.present ? data.payload.value : this.payload,
      state: data.state.present ? data.state.value : this.state,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TackleMediaIntentRow(')
          ..write('id: $id, ')
          ..write('ownerId: $ownerId, ')
          ..write('tackleId: $tackleId, ')
          ..write('action: $action, ')
          ..write('photoIds: $photoIds, ')
          ..write('payload: $payload, ')
          ..write('state: $state, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    ownerId,
    tackleId,
    action,
    photoIds,
    payload,
    state,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TackleMediaIntentRow &&
          other.id == this.id &&
          other.ownerId == this.ownerId &&
          other.tackleId == this.tackleId &&
          other.action == this.action &&
          other.photoIds == this.photoIds &&
          other.payload == this.payload &&
          other.state == this.state &&
          other.createdAt == this.createdAt);
}

class TackleMediaIntentsCompanion
    extends UpdateCompanion<TackleMediaIntentRow> {
  final Value<String> id;
  final Value<String> ownerId;
  final Value<String> tackleId;
  final Value<String> action;
  final Value<String> photoIds;
  final Value<String> payload;
  final Value<String> state;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const TackleMediaIntentsCompanion({
    this.id = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.tackleId = const Value.absent(),
    this.action = const Value.absent(),
    this.photoIds = const Value.absent(),
    this.payload = const Value.absent(),
    this.state = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TackleMediaIntentsCompanion.insert({
    required String id,
    required String ownerId,
    required String tackleId,
    required String action,
    required String photoIds,
    required String payload,
    required String state,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerId = Value(ownerId),
       tackleId = Value(tackleId),
       action = Value(action),
       photoIds = Value(photoIds),
       payload = Value(payload),
       state = Value(state),
       createdAt = Value(createdAt);
  static Insertable<TackleMediaIntentRow> custom({
    Expression<String>? id,
    Expression<String>? ownerId,
    Expression<String>? tackleId,
    Expression<String>? action,
    Expression<String>? photoIds,
    Expression<String>? payload,
    Expression<String>? state,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerId != null) 'owner_id': ownerId,
      if (tackleId != null) 'tackle_id': tackleId,
      if (action != null) 'action': action,
      if (photoIds != null) 'photo_ids': photoIds,
      if (payload != null) 'payload': payload,
      if (state != null) 'state': state,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TackleMediaIntentsCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerId,
    Value<String>? tackleId,
    Value<String>? action,
    Value<String>? photoIds,
    Value<String>? payload,
    Value<String>? state,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return TackleMediaIntentsCompanion(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      tackleId: tackleId ?? this.tackleId,
      action: action ?? this.action,
      photoIds: photoIds ?? this.photoIds,
      payload: payload ?? this.payload,
      state: state ?? this.state,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (tackleId.present) {
      map['tackle_id'] = Variable<String>(tackleId.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (photoIds.present) {
      map['photo_ids'] = Variable<String>(photoIds.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TackleMediaIntentsCompanion(')
          ..write('id: $id, ')
          ..write('ownerId: $ownerId, ')
          ..write('tackleId: $tackleId, ')
          ..write('action: $action, ')
          ..write('photoIds: $photoIds, ')
          ..write('payload: $payload, ')
          ..write('state: $state, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TackleRecognitionsTable extends TackleRecognitions
    with TableInfo<$TackleRecognitionsTable, TackleRecognitionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TackleRecognitionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, id, payload, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tackle_recognitions';
  @override
  VerificationContext validateIntegrity(
    Insertable<TackleRecognitionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  TackleRecognitionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TackleRecognitionRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TackleRecognitionsTable createAlias(String alias) {
    return $TackleRecognitionsTable(attachedDatabase, alias);
  }
}

class TackleRecognitionRow extends DataClass
    implements Insertable<TackleRecognitionRow> {
  final String ownerId;
  final String id;
  final String payload;
  final DateTime updatedAt;
  const TackleRecognitionRow({
    required this.ownerId,
    required this.id,
    required this.payload,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TackleRecognitionsCompanion toCompanion(bool nullToAbsent) {
    return TackleRecognitionsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      payload: Value(payload),
      updatedAt: Value(updatedAt),
    );
  }

  factory TackleRecognitionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TackleRecognitionRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  TackleRecognitionRow copyWith({
    String? ownerId,
    String? id,
    String? payload,
    DateTime? updatedAt,
  }) => TackleRecognitionRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TackleRecognitionRow copyWithCompanion(TackleRecognitionsCompanion data) {
    return TackleRecognitionRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TackleRecognitionRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, id, payload, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TackleRecognitionRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.updatedAt == this.updatedAt);
}

class TackleRecognitionsCompanion
    extends UpdateCompanion<TackleRecognitionRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> payload;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const TackleRecognitionsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TackleRecognitionsCompanion.insert({
    required String ownerId,
    required String id,
    required String payload,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<TackleRecognitionRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TackleRecognitionsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? payload,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return TackleRecognitionsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TackleRecognitionsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishRecognitionsTable extends FishRecognitions
    with TableInfo<$FishRecognitionsTable, FishRecognitionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishRecognitionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, id, payload, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fish_recognitions';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishRecognitionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  FishRecognitionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishRecognitionRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $FishRecognitionsTable createAlias(String alias) {
    return $FishRecognitionsTable(attachedDatabase, alias);
  }
}

class FishRecognitionRow extends DataClass
    implements Insertable<FishRecognitionRow> {
  final String ownerId;
  final String id;
  final String payload;
  final DateTime updatedAt;
  const FishRecognitionRow({
    required this.ownerId,
    required this.id,
    required this.payload,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  FishRecognitionsCompanion toCompanion(bool nullToAbsent) {
    return FishRecognitionsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      payload: Value(payload),
      updatedAt: Value(updatedAt),
    );
  }

  factory FishRecognitionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishRecognitionRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  FishRecognitionRow copyWith({
    String? ownerId,
    String? id,
    String? payload,
    DateTime? updatedAt,
  }) => FishRecognitionRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  FishRecognitionRow copyWithCompanion(FishRecognitionsCompanion data) {
    return FishRecognitionRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishRecognitionRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, id, payload, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishRecognitionRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.updatedAt == this.updatedAt);
}

class FishRecognitionsCompanion extends UpdateCompanion<FishRecognitionRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> payload;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const FishRecognitionsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishRecognitionsCompanion.insert({
    required String ownerId,
    required String id,
    required String payload,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<FishRecognitionRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishRecognitionsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? payload,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return FishRecognitionsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishRecognitionsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishRecognitionReviewsTable extends FishRecognitionReviews
    with TableInfo<$FishRecognitionReviewsTable, FishRecognitionReviewRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishRecognitionReviewsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, id, payload, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fish_recognition_reviews';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishRecognitionReviewRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  FishRecognitionReviewRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishRecognitionReviewRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $FishRecognitionReviewsTable createAlias(String alias) {
    return $FishRecognitionReviewsTable(attachedDatabase, alias);
  }
}

class FishRecognitionReviewRow extends DataClass
    implements Insertable<FishRecognitionReviewRow> {
  final String ownerId;
  final String id;
  final String payload;
  final DateTime updatedAt;
  const FishRecognitionReviewRow({
    required this.ownerId,
    required this.id,
    required this.payload,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  FishRecognitionReviewsCompanion toCompanion(bool nullToAbsent) {
    return FishRecognitionReviewsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      payload: Value(payload),
      updatedAt: Value(updatedAt),
    );
  }

  factory FishRecognitionReviewRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishRecognitionReviewRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  FishRecognitionReviewRow copyWith({
    String? ownerId,
    String? id,
    String? payload,
    DateTime? updatedAt,
  }) => FishRecognitionReviewRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  FishRecognitionReviewRow copyWithCompanion(
    FishRecognitionReviewsCompanion data,
  ) {
    return FishRecognitionReviewRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishRecognitionReviewRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, id, payload, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishRecognitionReviewRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.updatedAt == this.updatedAt);
}

class FishRecognitionReviewsCompanion
    extends UpdateCompanion<FishRecognitionReviewRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> payload;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const FishRecognitionReviewsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishRecognitionReviewsCompanion.insert({
    required String ownerId,
    required String id,
    required String payload,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<FishRecognitionReviewRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishRecognitionReviewsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? payload,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return FishRecognitionReviewsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishRecognitionReviewsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SpeciesCatalogSnapshotsTable extends SpeciesCatalogSnapshots
    with TableInfo<$SpeciesCatalogSnapshotsTable, SpeciesCatalogSnapshotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpeciesCatalogSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<String> version = GeneratedColumn<String>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _metadataMeta = const VerificationMeta(
    'metadata',
  );
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
    'metadata',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    version,
    metadata,
    state,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'species_catalog_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpeciesCatalogSnapshotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('metadata')) {
      context.handle(
        _metadataMeta,
        metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta),
      );
    } else if (isInserting) {
      context.missing(_metadataMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SpeciesCatalogSnapshotRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpeciesCatalogSnapshotRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}version'],
      )!,
      metadata: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SpeciesCatalogSnapshotsTable createAlias(String alias) {
    return $SpeciesCatalogSnapshotsTable(attachedDatabase, alias);
  }
}

class SpeciesCatalogSnapshotRow extends DataClass
    implements Insertable<SpeciesCatalogSnapshotRow> {
  final String id;
  final String version;
  final String metadata;
  final String state;
  final DateTime createdAt;
  const SpeciesCatalogSnapshotRow({
    required this.id,
    required this.version,
    required this.metadata,
    required this.state,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['version'] = Variable<String>(version);
    map['metadata'] = Variable<String>(metadata);
    map['state'] = Variable<String>(state);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SpeciesCatalogSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return SpeciesCatalogSnapshotsCompanion(
      id: Value(id),
      version: Value(version),
      metadata: Value(metadata),
      state: Value(state),
      createdAt: Value(createdAt),
    );
  }

  factory SpeciesCatalogSnapshotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpeciesCatalogSnapshotRow(
      id: serializer.fromJson<String>(json['id']),
      version: serializer.fromJson<String>(json['version']),
      metadata: serializer.fromJson<String>(json['metadata']),
      state: serializer.fromJson<String>(json['state']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'version': serializer.toJson<String>(version),
      'metadata': serializer.toJson<String>(metadata),
      'state': serializer.toJson<String>(state),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SpeciesCatalogSnapshotRow copyWith({
    String? id,
    String? version,
    String? metadata,
    String? state,
    DateTime? createdAt,
  }) => SpeciesCatalogSnapshotRow(
    id: id ?? this.id,
    version: version ?? this.version,
    metadata: metadata ?? this.metadata,
    state: state ?? this.state,
    createdAt: createdAt ?? this.createdAt,
  );
  SpeciesCatalogSnapshotRow copyWithCompanion(
    SpeciesCatalogSnapshotsCompanion data,
  ) {
    return SpeciesCatalogSnapshotRow(
      id: data.id.present ? data.id.value : this.id,
      version: data.version.present ? data.version.value : this.version,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
      state: data.state.present ? data.state.value : this.state,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpeciesCatalogSnapshotRow(')
          ..write('id: $id, ')
          ..write('version: $version, ')
          ..write('metadata: $metadata, ')
          ..write('state: $state, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, version, metadata, state, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpeciesCatalogSnapshotRow &&
          other.id == this.id &&
          other.version == this.version &&
          other.metadata == this.metadata &&
          other.state == this.state &&
          other.createdAt == this.createdAt);
}

class SpeciesCatalogSnapshotsCompanion
    extends UpdateCompanion<SpeciesCatalogSnapshotRow> {
  final Value<String> id;
  final Value<String> version;
  final Value<String> metadata;
  final Value<String> state;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SpeciesCatalogSnapshotsCompanion({
    this.id = const Value.absent(),
    this.version = const Value.absent(),
    this.metadata = const Value.absent(),
    this.state = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SpeciesCatalogSnapshotsCompanion.insert({
    required String id,
    required String version,
    required String metadata,
    required String state,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       version = Value(version),
       metadata = Value(metadata),
       state = Value(state),
       createdAt = Value(createdAt);
  static Insertable<SpeciesCatalogSnapshotRow> custom({
    Expression<String>? id,
    Expression<String>? version,
    Expression<String>? metadata,
    Expression<String>? state,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (version != null) 'version': version,
      if (metadata != null) 'metadata': metadata,
      if (state != null) 'state': state,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SpeciesCatalogSnapshotsCompanion copyWith({
    Value<String>? id,
    Value<String>? version,
    Value<String>? metadata,
    Value<String>? state,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return SpeciesCatalogSnapshotsCompanion(
      id: id ?? this.id,
      version: version ?? this.version,
      metadata: metadata ?? this.metadata,
      state: state ?? this.state,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (version.present) {
      map['version'] = Variable<String>(version.value);
    }
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpeciesCatalogSnapshotsCompanion(')
          ..write('id: $id, ')
          ..write('version: $version, ')
          ..write('metadata: $metadata, ')
          ..write('state: $state, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SpeciesTaxaTable extends SpeciesTaxa
    with TableInfo<$SpeciesTaxaTable, SpeciesTaxonRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpeciesTaxaTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _snapshotIdMeta = const VerificationMeta(
    'snapshotId',
  );
  @override
  late final GeneratedColumn<String> snapshotId = GeneratedColumn<String>(
    'snapshot_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _searchTextMeta = const VerificationMeta(
    'searchText',
  );
  @override
  late final GeneratedColumn<String> searchText = GeneratedColumn<String>(
    'search_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [snapshotId, id, payload, searchText];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'species_taxa';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpeciesTaxonRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('snapshot_id')) {
      context.handle(
        _snapshotIdMeta,
        snapshotId.isAcceptableOrUnknown(data['snapshot_id']!, _snapshotIdMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('search_text')) {
      context.handle(
        _searchTextMeta,
        searchText.isAcceptableOrUnknown(data['search_text']!, _searchTextMeta),
      );
    } else if (isInserting) {
      context.missing(_searchTextMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {snapshotId, id};
  @override
  SpeciesTaxonRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpeciesTaxonRow(
      snapshotId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      searchText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}search_text'],
      )!,
    );
  }

  @override
  $SpeciesTaxaTable createAlias(String alias) {
    return $SpeciesTaxaTable(attachedDatabase, alias);
  }
}

class SpeciesTaxonRow extends DataClass implements Insertable<SpeciesTaxonRow> {
  final String snapshotId;
  final String id;
  final String payload;
  final String searchText;
  const SpeciesTaxonRow({
    required this.snapshotId,
    required this.id,
    required this.payload,
    required this.searchText,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['snapshot_id'] = Variable<String>(snapshotId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    map['search_text'] = Variable<String>(searchText);
    return map;
  }

  SpeciesTaxaCompanion toCompanion(bool nullToAbsent) {
    return SpeciesTaxaCompanion(
      snapshotId: Value(snapshotId),
      id: Value(id),
      payload: Value(payload),
      searchText: Value(searchText),
    );
  }

  factory SpeciesTaxonRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpeciesTaxonRow(
      snapshotId: serializer.fromJson<String>(json['snapshotId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      searchText: serializer.fromJson<String>(json['searchText']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'snapshotId': serializer.toJson<String>(snapshotId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'searchText': serializer.toJson<String>(searchText),
    };
  }

  SpeciesTaxonRow copyWith({
    String? snapshotId,
    String? id,
    String? payload,
    String? searchText,
  }) => SpeciesTaxonRow(
    snapshotId: snapshotId ?? this.snapshotId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    searchText: searchText ?? this.searchText,
  );
  SpeciesTaxonRow copyWithCompanion(SpeciesTaxaCompanion data) {
    return SpeciesTaxonRow(
      snapshotId: data.snapshotId.present
          ? data.snapshotId.value
          : this.snapshotId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      searchText: data.searchText.present
          ? data.searchText.value
          : this.searchText,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpeciesTaxonRow(')
          ..write('snapshotId: $snapshotId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('searchText: $searchText')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(snapshotId, id, payload, searchText);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpeciesTaxonRow &&
          other.snapshotId == this.snapshotId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.searchText == this.searchText);
}

class SpeciesTaxaCompanion extends UpdateCompanion<SpeciesTaxonRow> {
  final Value<String> snapshotId;
  final Value<String> id;
  final Value<String> payload;
  final Value<String> searchText;
  final Value<int> rowid;
  const SpeciesTaxaCompanion({
    this.snapshotId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.searchText = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SpeciesTaxaCompanion.insert({
    required String snapshotId,
    required String id,
    required String payload,
    required String searchText,
    this.rowid = const Value.absent(),
  }) : snapshotId = Value(snapshotId),
       id = Value(id),
       payload = Value(payload),
       searchText = Value(searchText);
  static Insertable<SpeciesTaxonRow> custom({
    Expression<String>? snapshotId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<String>? searchText,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (snapshotId != null) 'snapshot_id': snapshotId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (searchText != null) 'search_text': searchText,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SpeciesTaxaCompanion copyWith({
    Value<String>? snapshotId,
    Value<String>? id,
    Value<String>? payload,
    Value<String>? searchText,
    Value<int>? rowid,
  }) {
    return SpeciesTaxaCompanion(
      snapshotId: snapshotId ?? this.snapshotId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      searchText: searchText ?? this.searchText,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (snapshotId.present) {
      map['snapshot_id'] = Variable<String>(snapshotId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (searchText.present) {
      map['search_text'] = Variable<String>(searchText.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpeciesTaxaCompanion(')
          ..write('snapshotId: $snapshotId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('searchText: $searchText, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SpeciesCatalogStateTable extends SpeciesCatalogState
    with TableInfo<$SpeciesCatalogStateTable, SpeciesCatalogStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpeciesCatalogStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'species_catalog_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpeciesCatalogStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  SpeciesCatalogStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpeciesCatalogStateRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $SpeciesCatalogStateTable createAlias(String alias) {
    return $SpeciesCatalogStateTable(attachedDatabase, alias);
  }
}

class SpeciesCatalogStateRow extends DataClass
    implements Insertable<SpeciesCatalogStateRow> {
  final String key;
  final String value;
  const SpeciesCatalogStateRow({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  SpeciesCatalogStateCompanion toCompanion(bool nullToAbsent) {
    return SpeciesCatalogStateCompanion(key: Value(key), value: Value(value));
  }

  factory SpeciesCatalogStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpeciesCatalogStateRow(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  SpeciesCatalogStateRow copyWith({String? key, String? value}) =>
      SpeciesCatalogStateRow(key: key ?? this.key, value: value ?? this.value);
  SpeciesCatalogStateRow copyWithCompanion(SpeciesCatalogStateCompanion data) {
    return SpeciesCatalogStateRow(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpeciesCatalogStateRow(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpeciesCatalogStateRow &&
          other.key == this.key &&
          other.value == this.value);
}

class SpeciesCatalogStateCompanion
    extends UpdateCompanion<SpeciesCatalogStateRow> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const SpeciesCatalogStateCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SpeciesCatalogStateCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<SpeciesCatalogStateRow> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SpeciesCatalogStateCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return SpeciesCatalogStateCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpeciesCatalogStateCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TackleCategoryCatalogsTable extends TackleCategoryCatalogs
    with TableInfo<$TackleCategoryCatalogsTable, TackleCategoryCatalogRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TackleCategoryCatalogsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, payload, fetchedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tackle_category_catalogs';
  @override
  VerificationContext validateIntegrity(
    Insertable<TackleCategoryCatalogRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  TackleCategoryCatalogRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TackleCategoryCatalogRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $TackleCategoryCatalogsTable createAlias(String alias) {
    return $TackleCategoryCatalogsTable(attachedDatabase, alias);
  }
}

class TackleCategoryCatalogRow extends DataClass
    implements Insertable<TackleCategoryCatalogRow> {
  final String key;
  final String payload;
  final DateTime fetchedAt;
  const TackleCategoryCatalogRow({
    required this.key,
    required this.payload,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['payload'] = Variable<String>(payload);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  TackleCategoryCatalogsCompanion toCompanion(bool nullToAbsent) {
    return TackleCategoryCatalogsCompanion(
      key: Value(key),
      payload: Value(payload),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory TackleCategoryCatalogRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TackleCategoryCatalogRow(
      key: serializer.fromJson<String>(json['key']),
      payload: serializer.fromJson<String>(json['payload']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'payload': serializer.toJson<String>(payload),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  TackleCategoryCatalogRow copyWith({
    String? key,
    String? payload,
    DateTime? fetchedAt,
  }) => TackleCategoryCatalogRow(
    key: key ?? this.key,
    payload: payload ?? this.payload,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  TackleCategoryCatalogRow copyWithCompanion(
    TackleCategoryCatalogsCompanion data,
  ) {
    return TackleCategoryCatalogRow(
      key: data.key.present ? data.key.value : this.key,
      payload: data.payload.present ? data.payload.value : this.payload,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TackleCategoryCatalogRow(')
          ..write('key: $key, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, payload, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TackleCategoryCatalogRow &&
          other.key == this.key &&
          other.payload == this.payload &&
          other.fetchedAt == this.fetchedAt);
}

class TackleCategoryCatalogsCompanion
    extends UpdateCompanion<TackleCategoryCatalogRow> {
  final Value<String> key;
  final Value<String> payload;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const TackleCategoryCatalogsCompanion({
    this.key = const Value.absent(),
    this.payload = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TackleCategoryCatalogsCompanion.insert({
    required String key,
    required String payload,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       payload = Value(payload),
       fetchedAt = Value(fetchedAt);
  static Insertable<TackleCategoryCatalogRow> custom({
    Expression<String>? key,
    Expression<String>? payload,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (payload != null) 'payload': payload,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TackleCategoryCatalogsCompanion copyWith({
    Value<String>? key,
    Value<String>? payload,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return TackleCategoryCatalogsCompanion(
      key: key ?? this.key,
      payload: payload ?? this.payload,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TackleCategoryCatalogsCompanion(')
          ..write('key: $key, ')
          ..write('payload: $payload, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingSessionsTable extends FishingSessions
    with TableInfo<$FishingSessionsTable, FishingSessionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingSessionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endedAtMeta = const VerificationMeta(
    'endedAt',
  );
  @override
  late final GeneratedColumn<DateTime> endedAt = GeneratedColumn<DateTime>(
    'ended_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    id,
    status,
    payload,
    version,
    startedAt,
    endedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_sessions';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingSessionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('ended_at')) {
      context.handle(
        _endedAtMeta,
        endedAt.isAcceptableOrUnknown(data['ended_at']!, _endedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  FishingSessionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingSessionRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}started_at'],
      )!,
      endedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}ended_at'],
      ),
    );
  }

  @override
  $FishingSessionsTable createAlias(String alias) {
    return $FishingSessionsTable(attachedDatabase, alias);
  }
}

class FishingSessionRow extends DataClass
    implements Insertable<FishingSessionRow> {
  final String ownerId;
  final String id;
  final String status;
  final String payload;
  final int version;
  final DateTime startedAt;
  final DateTime? endedAt;
  const FishingSessionRow({
    required this.ownerId,
    required this.id,
    required this.status,
    required this.payload,
    required this.version,
    required this.startedAt,
    this.endedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['status'] = Variable<String>(status);
    map['payload'] = Variable<String>(payload);
    map['version'] = Variable<int>(version);
    map['started_at'] = Variable<DateTime>(startedAt);
    if (!nullToAbsent || endedAt != null) {
      map['ended_at'] = Variable<DateTime>(endedAt);
    }
    return map;
  }

  FishingSessionsCompanion toCompanion(bool nullToAbsent) {
    return FishingSessionsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      status: Value(status),
      payload: Value(payload),
      version: Value(version),
      startedAt: Value(startedAt),
      endedAt: endedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAt),
    );
  }

  factory FishingSessionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingSessionRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      status: serializer.fromJson<String>(json['status']),
      payload: serializer.fromJson<String>(json['payload']),
      version: serializer.fromJson<int>(json['version']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      endedAt: serializer.fromJson<DateTime?>(json['endedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'status': serializer.toJson<String>(status),
      'payload': serializer.toJson<String>(payload),
      'version': serializer.toJson<int>(version),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'endedAt': serializer.toJson<DateTime?>(endedAt),
    };
  }

  FishingSessionRow copyWith({
    String? ownerId,
    String? id,
    String? status,
    String? payload,
    int? version,
    DateTime? startedAt,
    Value<DateTime?> endedAt = const Value.absent(),
  }) => FishingSessionRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    status: status ?? this.status,
    payload: payload ?? this.payload,
    version: version ?? this.version,
    startedAt: startedAt ?? this.startedAt,
    endedAt: endedAt.present ? endedAt.value : this.endedAt,
  );
  FishingSessionRow copyWithCompanion(FishingSessionsCompanion data) {
    return FishingSessionRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      status: data.status.present ? data.status.value : this.status,
      payload: data.payload.present ? data.payload.value : this.payload,
      version: data.version.present ? data.version.value : this.version,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      endedAt: data.endedAt.present ? data.endedAt.value : this.endedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingSessionRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('status: $status, ')
          ..write('payload: $payload, ')
          ..write('version: $version, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerId, id, status, payload, version, startedAt, endedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingSessionRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.status == this.status &&
          other.payload == this.payload &&
          other.version == this.version &&
          other.startedAt == this.startedAt &&
          other.endedAt == this.endedAt);
}

class FishingSessionsCompanion extends UpdateCompanion<FishingSessionRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> status;
  final Value<String> payload;
  final Value<int> version;
  final Value<DateTime> startedAt;
  final Value<DateTime?> endedAt;
  final Value<int> rowid;
  const FishingSessionsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.status = const Value.absent(),
    this.payload = const Value.absent(),
    this.version = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.endedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingSessionsCompanion.insert({
    required String ownerId,
    required String id,
    required String status,
    required String payload,
    required int version,
    required DateTime startedAt,
    this.endedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       status = Value(status),
       payload = Value(payload),
       version = Value(version),
       startedAt = Value(startedAt);
  static Insertable<FishingSessionRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? status,
    Expression<String>? payload,
    Expression<int>? version,
    Expression<DateTime>? startedAt,
    Expression<DateTime>? endedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (status != null) 'status': status,
      if (payload != null) 'payload': payload,
      if (version != null) 'version': version,
      if (startedAt != null) 'started_at': startedAt,
      if (endedAt != null) 'ended_at': endedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingSessionsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? status,
    Value<String>? payload,
    Value<int>? version,
    Value<DateTime>? startedAt,
    Value<DateTime?>? endedAt,
    Value<int>? rowid,
  }) {
    return FishingSessionsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      status: status ?? this.status,
      payload: payload ?? this.payload,
      version: version ?? this.version,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (endedAt.present) {
      map['ended_at'] = Variable<DateTime>(endedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingSessionsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('status: $status, ')
          ..write('payload: $payload, ')
          ..write('version: $version, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingEventsTable extends FishingEvents
    with TableInfo<$FishingEventsTable, FishingEventRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localOrdinalMeta = const VerificationMeta(
    'localOrdinal',
  );
  @override
  late final GeneratedColumn<int> localOrdinal = GeneratedColumn<int>(
    'local_ordinal',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedMeta = const VerificationMeta(
    'deleted',
  );
  @override
  late final GeneratedColumn<bool> deleted = GeneratedColumn<bool>(
    'deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("deleted" IN (0, 1))',
    ),
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<DateTime> occurredAt = GeneratedColumn<DateTime>(
    'occurred_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    id,
    sessionId,
    version,
    localOrdinal,
    type,
    deleted,
    occurredAt,
    payload,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingEventRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('local_ordinal')) {
      context.handle(
        _localOrdinalMeta,
        localOrdinal.isAcceptableOrUnknown(
          data['local_ordinal']!,
          _localOrdinalMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_localOrdinalMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('deleted')) {
      context.handle(
        _deletedMeta,
        deleted.isAcceptableOrUnknown(data['deleted']!, _deletedMeta),
      );
    } else if (isInserting) {
      context.missing(_deletedMeta);
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_occurredAtMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  FishingEventRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingEventRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      localOrdinal: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}local_ordinal'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      deleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}deleted'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}occurred_at'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $FishingEventsTable createAlias(String alias) {
    return $FishingEventsTable(attachedDatabase, alias);
  }
}

class FishingEventRow extends DataClass implements Insertable<FishingEventRow> {
  final String ownerId;
  final String id;
  final String sessionId;
  final int version;
  final int localOrdinal;
  final String type;
  final bool deleted;
  final DateTime occurredAt;
  final String payload;
  const FishingEventRow({
    required this.ownerId,
    required this.id,
    required this.sessionId,
    required this.version,
    required this.localOrdinal,
    required this.type,
    required this.deleted,
    required this.occurredAt,
    required this.payload,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['session_id'] = Variable<String>(sessionId);
    map['version'] = Variable<int>(version);
    map['local_ordinal'] = Variable<int>(localOrdinal);
    map['type'] = Variable<String>(type);
    map['deleted'] = Variable<bool>(deleted);
    map['occurred_at'] = Variable<DateTime>(occurredAt);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  FishingEventsCompanion toCompanion(bool nullToAbsent) {
    return FishingEventsCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      sessionId: Value(sessionId),
      version: Value(version),
      localOrdinal: Value(localOrdinal),
      type: Value(type),
      deleted: Value(deleted),
      occurredAt: Value(occurredAt),
      payload: Value(payload),
    );
  }

  factory FishingEventRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingEventRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      version: serializer.fromJson<int>(json['version']),
      localOrdinal: serializer.fromJson<int>(json['localOrdinal']),
      type: serializer.fromJson<String>(json['type']),
      deleted: serializer.fromJson<bool>(json['deleted']),
      occurredAt: serializer.fromJson<DateTime>(json['occurredAt']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'sessionId': serializer.toJson<String>(sessionId),
      'version': serializer.toJson<int>(version),
      'localOrdinal': serializer.toJson<int>(localOrdinal),
      'type': serializer.toJson<String>(type),
      'deleted': serializer.toJson<bool>(deleted),
      'occurredAt': serializer.toJson<DateTime>(occurredAt),
      'payload': serializer.toJson<String>(payload),
    };
  }

  FishingEventRow copyWith({
    String? ownerId,
    String? id,
    String? sessionId,
    int? version,
    int? localOrdinal,
    String? type,
    bool? deleted,
    DateTime? occurredAt,
    String? payload,
  }) => FishingEventRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    sessionId: sessionId ?? this.sessionId,
    version: version ?? this.version,
    localOrdinal: localOrdinal ?? this.localOrdinal,
    type: type ?? this.type,
    deleted: deleted ?? this.deleted,
    occurredAt: occurredAt ?? this.occurredAt,
    payload: payload ?? this.payload,
  );
  FishingEventRow copyWithCompanion(FishingEventsCompanion data) {
    return FishingEventRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      version: data.version.present ? data.version.value : this.version,
      localOrdinal: data.localOrdinal.present
          ? data.localOrdinal.value
          : this.localOrdinal,
      type: data.type.present ? data.type.value : this.type,
      deleted: data.deleted.present ? data.deleted.value : this.deleted,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingEventRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('version: $version, ')
          ..write('localOrdinal: $localOrdinal, ')
          ..write('type: $type, ')
          ..write('deleted: $deleted, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    ownerId,
    id,
    sessionId,
    version,
    localOrdinal,
    type,
    deleted,
    occurredAt,
    payload,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingEventRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.sessionId == this.sessionId &&
          other.version == this.version &&
          other.localOrdinal == this.localOrdinal &&
          other.type == this.type &&
          other.deleted == this.deleted &&
          other.occurredAt == this.occurredAt &&
          other.payload == this.payload);
}

class FishingEventsCompanion extends UpdateCompanion<FishingEventRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> sessionId;
  final Value<int> version;
  final Value<int> localOrdinal;
  final Value<String> type;
  final Value<bool> deleted;
  final Value<DateTime> occurredAt;
  final Value<String> payload;
  final Value<int> rowid;
  const FishingEventsCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.version = const Value.absent(),
    this.localOrdinal = const Value.absent(),
    this.type = const Value.absent(),
    this.deleted = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingEventsCompanion.insert({
    required String ownerId,
    required String id,
    required String sessionId,
    required int version,
    required int localOrdinal,
    required String type,
    required bool deleted,
    required DateTime occurredAt,
    required String payload,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       sessionId = Value(sessionId),
       version = Value(version),
       localOrdinal = Value(localOrdinal),
       type = Value(type),
       deleted = Value(deleted),
       occurredAt = Value(occurredAt),
       payload = Value(payload);
  static Insertable<FishingEventRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? sessionId,
    Expression<int>? version,
    Expression<int>? localOrdinal,
    Expression<String>? type,
    Expression<bool>? deleted,
    Expression<DateTime>? occurredAt,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (sessionId != null) 'session_id': sessionId,
      if (version != null) 'version': version,
      if (localOrdinal != null) 'local_ordinal': localOrdinal,
      if (type != null) 'type': type,
      if (deleted != null) 'deleted': deleted,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingEventsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? sessionId,
    Value<int>? version,
    Value<int>? localOrdinal,
    Value<String>? type,
    Value<bool>? deleted,
    Value<DateTime>? occurredAt,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return FishingEventsCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      version: version ?? this.version,
      localOrdinal: localOrdinal ?? this.localOrdinal,
      type: type ?? this.type,
      deleted: deleted ?? this.deleted,
      occurredAt: occurredAt ?? this.occurredAt,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (localOrdinal.present) {
      map['local_ordinal'] = Variable<int>(localOrdinal.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (deleted.present) {
      map['deleted'] = Variable<bool>(deleted.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<DateTime>(occurredAt.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingEventsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('version: $version, ')
          ..write('localOrdinal: $localOrdinal, ')
          ..write('type: $type, ')
          ..write('deleted: $deleted, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CatchDetailsTable extends CatchDetails
    with TableInfo<$CatchDetailsTable, CatchDetailRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CatchDetailsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedMeta = const VerificationMeta(
    'deleted',
  );
  @override
  late final GeneratedColumn<bool> deleted = GeneratedColumn<bool>(
    'deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("deleted" IN (0, 1))',
    ),
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    eventId,
    sessionId,
    version,
    deleted,
    payload,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'catch_details';
  @override
  VerificationContext validateIntegrity(
    Insertable<CatchDetailRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('deleted')) {
      context.handle(
        _deletedMeta,
        deleted.isAcceptableOrUnknown(data['deleted']!, _deletedMeta),
      );
    } else if (isInserting) {
      context.missing(_deletedMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, eventId};
  @override
  CatchDetailRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CatchDetailRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      deleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}deleted'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $CatchDetailsTable createAlias(String alias) {
    return $CatchDetailsTable(attachedDatabase, alias);
  }
}

class CatchDetailRow extends DataClass implements Insertable<CatchDetailRow> {
  final String ownerId;
  final String eventId;
  final String sessionId;
  final int version;
  final bool deleted;
  final String payload;
  final DateTime createdAt;
  final DateTime updatedAt;
  const CatchDetailRow({
    required this.ownerId,
    required this.eventId,
    required this.sessionId,
    required this.version,
    required this.deleted,
    required this.payload,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['event_id'] = Variable<String>(eventId);
    map['session_id'] = Variable<String>(sessionId);
    map['version'] = Variable<int>(version);
    map['deleted'] = Variable<bool>(deleted);
    map['payload'] = Variable<String>(payload);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  CatchDetailsCompanion toCompanion(bool nullToAbsent) {
    return CatchDetailsCompanion(
      ownerId: Value(ownerId),
      eventId: Value(eventId),
      sessionId: Value(sessionId),
      version: Value(version),
      deleted: Value(deleted),
      payload: Value(payload),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory CatchDetailRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CatchDetailRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      eventId: serializer.fromJson<String>(json['eventId']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      version: serializer.fromJson<int>(json['version']),
      deleted: serializer.fromJson<bool>(json['deleted']),
      payload: serializer.fromJson<String>(json['payload']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'eventId': serializer.toJson<String>(eventId),
      'sessionId': serializer.toJson<String>(sessionId),
      'version': serializer.toJson<int>(version),
      'deleted': serializer.toJson<bool>(deleted),
      'payload': serializer.toJson<String>(payload),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  CatchDetailRow copyWith({
    String? ownerId,
    String? eventId,
    String? sessionId,
    int? version,
    bool? deleted,
    String? payload,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CatchDetailRow(
    ownerId: ownerId ?? this.ownerId,
    eventId: eventId ?? this.eventId,
    sessionId: sessionId ?? this.sessionId,
    version: version ?? this.version,
    deleted: deleted ?? this.deleted,
    payload: payload ?? this.payload,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  CatchDetailRow copyWithCompanion(CatchDetailsCompanion data) {
    return CatchDetailRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      version: data.version.present ? data.version.value : this.version,
      deleted: data.deleted.present ? data.deleted.value : this.deleted,
      payload: data.payload.present ? data.payload.value : this.payload,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CatchDetailRow(')
          ..write('ownerId: $ownerId, ')
          ..write('eventId: $eventId, ')
          ..write('sessionId: $sessionId, ')
          ..write('version: $version, ')
          ..write('deleted: $deleted, ')
          ..write('payload: $payload, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    ownerId,
    eventId,
    sessionId,
    version,
    deleted,
    payload,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CatchDetailRow &&
          other.ownerId == this.ownerId &&
          other.eventId == this.eventId &&
          other.sessionId == this.sessionId &&
          other.version == this.version &&
          other.deleted == this.deleted &&
          other.payload == this.payload &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class CatchDetailsCompanion extends UpdateCompanion<CatchDetailRow> {
  final Value<String> ownerId;
  final Value<String> eventId;
  final Value<String> sessionId;
  final Value<int> version;
  final Value<bool> deleted;
  final Value<String> payload;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const CatchDetailsCompanion({
    this.ownerId = const Value.absent(),
    this.eventId = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.version = const Value.absent(),
    this.deleted = const Value.absent(),
    this.payload = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CatchDetailsCompanion.insert({
    required String ownerId,
    required String eventId,
    required String sessionId,
    required int version,
    required bool deleted,
    required String payload,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       eventId = Value(eventId),
       sessionId = Value(sessionId),
       version = Value(version),
       deleted = Value(deleted),
       payload = Value(payload),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<CatchDetailRow> custom({
    Expression<String>? ownerId,
    Expression<String>? eventId,
    Expression<String>? sessionId,
    Expression<int>? version,
    Expression<bool>? deleted,
    Expression<String>? payload,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (eventId != null) 'event_id': eventId,
      if (sessionId != null) 'session_id': sessionId,
      if (version != null) 'version': version,
      if (deleted != null) 'deleted': deleted,
      if (payload != null) 'payload': payload,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CatchDetailsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? eventId,
    Value<String>? sessionId,
    Value<int>? version,
    Value<bool>? deleted,
    Value<String>? payload,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return CatchDetailsCompanion(
      ownerId: ownerId ?? this.ownerId,
      eventId: eventId ?? this.eventId,
      sessionId: sessionId ?? this.sessionId,
      version: version ?? this.version,
      deleted: deleted ?? this.deleted,
      payload: payload ?? this.payload,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (deleted.present) {
      map['deleted'] = Variable<bool>(deleted.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CatchDetailsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('eventId: $eventId, ')
          ..write('sessionId: $sessionId, ')
          ..write('version: $version, ')
          ..write('deleted: $deleted, ')
          ..write('payload: $payload, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CatchPhotoLinksTable extends CatchPhotoLinks
    with TableInfo<$CatchPhotoLinksTable, CatchPhotoLinkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CatchPhotoLinksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mediaIdMeta = const VerificationMeta(
    'mediaId',
  );
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
    'media_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    eventId,
    mediaId,
    scope,
    position,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'catch_photo_links';
  @override
  VerificationContext validateIntegrity(
    Insertable<CatchPhotoLinkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(
        _mediaIdMeta,
        mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta),
      );
    } else if (isInserting) {
      context.missing(_mediaIdMeta);
    }
    if (data.containsKey('scope')) {
      context.handle(
        _scopeMeta,
        scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, eventId, mediaId};
  @override
  CatchPhotoLinkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CatchPhotoLinkRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      mediaId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}media_id'],
      )!,
      scope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      ),
    );
  }

  @override
  $CatchPhotoLinksTable createAlias(String alias) {
    return $CatchPhotoLinksTable(attachedDatabase, alias);
  }
}

class CatchPhotoLinkRow extends DataClass
    implements Insertable<CatchPhotoLinkRow> {
  final String ownerId;
  final String eventId;
  final String mediaId;
  final String scope;
  final int? position;
  const CatchPhotoLinkRow({
    required this.ownerId,
    required this.eventId,
    required this.mediaId,
    required this.scope,
    this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['event_id'] = Variable<String>(eventId);
    map['media_id'] = Variable<String>(mediaId);
    map['scope'] = Variable<String>(scope);
    if (!nullToAbsent || position != null) {
      map['position'] = Variable<int>(position);
    }
    return map;
  }

  CatchPhotoLinksCompanion toCompanion(bool nullToAbsent) {
    return CatchPhotoLinksCompanion(
      ownerId: Value(ownerId),
      eventId: Value(eventId),
      mediaId: Value(mediaId),
      scope: Value(scope),
      position: position == null && nullToAbsent
          ? const Value.absent()
          : Value(position),
    );
  }

  factory CatchPhotoLinkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CatchPhotoLinkRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      eventId: serializer.fromJson<String>(json['eventId']),
      mediaId: serializer.fromJson<String>(json['mediaId']),
      scope: serializer.fromJson<String>(json['scope']),
      position: serializer.fromJson<int?>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'eventId': serializer.toJson<String>(eventId),
      'mediaId': serializer.toJson<String>(mediaId),
      'scope': serializer.toJson<String>(scope),
      'position': serializer.toJson<int?>(position),
    };
  }

  CatchPhotoLinkRow copyWith({
    String? ownerId,
    String? eventId,
    String? mediaId,
    String? scope,
    Value<int?> position = const Value.absent(),
  }) => CatchPhotoLinkRow(
    ownerId: ownerId ?? this.ownerId,
    eventId: eventId ?? this.eventId,
    mediaId: mediaId ?? this.mediaId,
    scope: scope ?? this.scope,
    position: position.present ? position.value : this.position,
  );
  CatchPhotoLinkRow copyWithCompanion(CatchPhotoLinksCompanion data) {
    return CatchPhotoLinkRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      scope: data.scope.present ? data.scope.value : this.scope,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CatchPhotoLinkRow(')
          ..write('ownerId: $ownerId, ')
          ..write('eventId: $eventId, ')
          ..write('mediaId: $mediaId, ')
          ..write('scope: $scope, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, eventId, mediaId, scope, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CatchPhotoLinkRow &&
          other.ownerId == this.ownerId &&
          other.eventId == this.eventId &&
          other.mediaId == this.mediaId &&
          other.scope == this.scope &&
          other.position == this.position);
}

class CatchPhotoLinksCompanion extends UpdateCompanion<CatchPhotoLinkRow> {
  final Value<String> ownerId;
  final Value<String> eventId;
  final Value<String> mediaId;
  final Value<String> scope;
  final Value<int?> position;
  final Value<int> rowid;
  const CatchPhotoLinksCompanion({
    this.ownerId = const Value.absent(),
    this.eventId = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.scope = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CatchPhotoLinksCompanion.insert({
    required String ownerId,
    required String eventId,
    required String mediaId,
    required String scope,
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       eventId = Value(eventId),
       mediaId = Value(mediaId),
       scope = Value(scope);
  static Insertable<CatchPhotoLinkRow> custom({
    Expression<String>? ownerId,
    Expression<String>? eventId,
    Expression<String>? mediaId,
    Expression<String>? scope,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (eventId != null) 'event_id': eventId,
      if (mediaId != null) 'media_id': mediaId,
      if (scope != null) 'scope': scope,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CatchPhotoLinksCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? eventId,
    Value<String>? mediaId,
    Value<String>? scope,
    Value<int?>? position,
    Value<int>? rowid,
  }) {
    return CatchPhotoLinksCompanion(
      ownerId: ownerId ?? this.ownerId,
      eventId: eventId ?? this.eventId,
      mediaId: mediaId ?? this.mediaId,
      scope: scope ?? this.scope,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CatchPhotoLinksCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('eventId: $eventId, ')
          ..write('mediaId: $mediaId, ')
          ..write('scope: $scope, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MediaDeletionGuardsTable extends MediaDeletionGuards
    with TableInfo<$MediaDeletionGuardsTable, MediaDeletionGuardRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MediaDeletionGuardsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mediaIdMeta = const VerificationMeta(
    'mediaId',
  );
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
    'media_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tokenMeta = const VerificationMeta('token');
  @override
  late final GeneratedColumn<String> token = GeneratedColumn<String>(
    'token',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    mediaId,
    token,
    createdAt,
    reason,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'media_deletion_guards';
  @override
  VerificationContext validateIntegrity(
    Insertable<MediaDeletionGuardRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(
        _mediaIdMeta,
        mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta),
      );
    } else if (isInserting) {
      context.missing(_mediaIdMeta);
    }
    if (data.containsKey('token')) {
      context.handle(
        _tokenMeta,
        token.isAcceptableOrUnknown(data['token']!, _tokenMeta),
      );
    } else if (isInserting) {
      context.missing(_tokenMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, mediaId};
  @override
  MediaDeletionGuardRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MediaDeletionGuardRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      mediaId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}media_id'],
      )!,
      token: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}token'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      ),
    );
  }

  @override
  $MediaDeletionGuardsTable createAlias(String alias) {
    return $MediaDeletionGuardsTable(attachedDatabase, alias);
  }
}

class MediaDeletionGuardRow extends DataClass
    implements Insertable<MediaDeletionGuardRow> {
  final String ownerId;
  final String mediaId;
  final String token;
  final DateTime createdAt;
  final String? reason;
  const MediaDeletionGuardRow({
    required this.ownerId,
    required this.mediaId,
    required this.token,
    required this.createdAt,
    this.reason,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['media_id'] = Variable<String>(mediaId);
    map['token'] = Variable<String>(token);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || reason != null) {
      map['reason'] = Variable<String>(reason);
    }
    return map;
  }

  MediaDeletionGuardsCompanion toCompanion(bool nullToAbsent) {
    return MediaDeletionGuardsCompanion(
      ownerId: Value(ownerId),
      mediaId: Value(mediaId),
      token: Value(token),
      createdAt: Value(createdAt),
      reason: reason == null && nullToAbsent
          ? const Value.absent()
          : Value(reason),
    );
  }

  factory MediaDeletionGuardRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MediaDeletionGuardRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      mediaId: serializer.fromJson<String>(json['mediaId']),
      token: serializer.fromJson<String>(json['token']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      reason: serializer.fromJson<String?>(json['reason']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'mediaId': serializer.toJson<String>(mediaId),
      'token': serializer.toJson<String>(token),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'reason': serializer.toJson<String?>(reason),
    };
  }

  MediaDeletionGuardRow copyWith({
    String? ownerId,
    String? mediaId,
    String? token,
    DateTime? createdAt,
    Value<String?> reason = const Value.absent(),
  }) => MediaDeletionGuardRow(
    ownerId: ownerId ?? this.ownerId,
    mediaId: mediaId ?? this.mediaId,
    token: token ?? this.token,
    createdAt: createdAt ?? this.createdAt,
    reason: reason.present ? reason.value : this.reason,
  );
  MediaDeletionGuardRow copyWithCompanion(MediaDeletionGuardsCompanion data) {
    return MediaDeletionGuardRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      token: data.token.present ? data.token.value : this.token,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      reason: data.reason.present ? data.reason.value : this.reason,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MediaDeletionGuardRow(')
          ..write('ownerId: $ownerId, ')
          ..write('mediaId: $mediaId, ')
          ..write('token: $token, ')
          ..write('createdAt: $createdAt, ')
          ..write('reason: $reason')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, mediaId, token, createdAt, reason);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MediaDeletionGuardRow &&
          other.ownerId == this.ownerId &&
          other.mediaId == this.mediaId &&
          other.token == this.token &&
          other.createdAt == this.createdAt &&
          other.reason == this.reason);
}

class MediaDeletionGuardsCompanion
    extends UpdateCompanion<MediaDeletionGuardRow> {
  final Value<String> ownerId;
  final Value<String> mediaId;
  final Value<String> token;
  final Value<DateTime> createdAt;
  final Value<String?> reason;
  final Value<int> rowid;
  const MediaDeletionGuardsCompanion({
    this.ownerId = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.token = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.reason = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MediaDeletionGuardsCompanion.insert({
    required String ownerId,
    required String mediaId,
    required String token,
    required DateTime createdAt,
    this.reason = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       mediaId = Value(mediaId),
       token = Value(token),
       createdAt = Value(createdAt);
  static Insertable<MediaDeletionGuardRow> custom({
    Expression<String>? ownerId,
    Expression<String>? mediaId,
    Expression<String>? token,
    Expression<DateTime>? createdAt,
    Expression<String>? reason,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (mediaId != null) 'media_id': mediaId,
      if (token != null) 'token': token,
      if (createdAt != null) 'created_at': createdAt,
      if (reason != null) 'reason': reason,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MediaDeletionGuardsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? mediaId,
    Value<String>? token,
    Value<DateTime>? createdAt,
    Value<String?>? reason,
    Value<int>? rowid,
  }) {
    return MediaDeletionGuardsCompanion(
      ownerId: ownerId ?? this.ownerId,
      mediaId: mediaId ?? this.mediaId,
      token: token ?? this.token,
      createdAt: createdAt ?? this.createdAt,
      reason: reason ?? this.reason,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (token.present) {
      map['token'] = Variable<String>(token.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MediaDeletionGuardsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('mediaId: $mediaId, ')
          ..write('token: $token, ')
          ..write('createdAt: $createdAt, ')
          ..write('reason: $reason, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingAutoPreferencesTable extends FishingAutoPreferences
    with TableInfo<$FishingAutoPreferencesTable, FishingAutoPreferenceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingAutoPreferencesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, enabled, version, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_auto_preferences';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingAutoPreferenceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    } else if (isInserting) {
      context.missing(_enabledMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId};
  @override
  FishingAutoPreferenceRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingAutoPreferenceRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $FishingAutoPreferencesTable createAlias(String alias) {
    return $FishingAutoPreferencesTable(attachedDatabase, alias);
  }
}

class FishingAutoPreferenceRow extends DataClass
    implements Insertable<FishingAutoPreferenceRow> {
  final String ownerId;
  final bool enabled;
  final int version;
  final DateTime updatedAt;
  const FishingAutoPreferenceRow({
    required this.ownerId,
    required this.enabled,
    required this.version,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['enabled'] = Variable<bool>(enabled);
    map['version'] = Variable<int>(version);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  FishingAutoPreferencesCompanion toCompanion(bool nullToAbsent) {
    return FishingAutoPreferencesCompanion(
      ownerId: Value(ownerId),
      enabled: Value(enabled),
      version: Value(version),
      updatedAt: Value(updatedAt),
    );
  }

  factory FishingAutoPreferenceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingAutoPreferenceRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      version: serializer.fromJson<int>(json['version']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'enabled': serializer.toJson<bool>(enabled),
      'version': serializer.toJson<int>(version),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  FishingAutoPreferenceRow copyWith({
    String? ownerId,
    bool? enabled,
    int? version,
    DateTime? updatedAt,
  }) => FishingAutoPreferenceRow(
    ownerId: ownerId ?? this.ownerId,
    enabled: enabled ?? this.enabled,
    version: version ?? this.version,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  FishingAutoPreferenceRow copyWithCompanion(
    FishingAutoPreferencesCompanion data,
  ) {
    return FishingAutoPreferenceRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      version: data.version.present ? data.version.value : this.version,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingAutoPreferenceRow(')
          ..write('ownerId: $ownerId, ')
          ..write('enabled: $enabled, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, enabled, version, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingAutoPreferenceRow &&
          other.ownerId == this.ownerId &&
          other.enabled == this.enabled &&
          other.version == this.version &&
          other.updatedAt == this.updatedAt);
}

class FishingAutoPreferencesCompanion
    extends UpdateCompanion<FishingAutoPreferenceRow> {
  final Value<String> ownerId;
  final Value<bool> enabled;
  final Value<int> version;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const FishingAutoPreferencesCompanion({
    this.ownerId = const Value.absent(),
    this.enabled = const Value.absent(),
    this.version = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingAutoPreferencesCompanion.insert({
    required String ownerId,
    required bool enabled,
    required int version,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       enabled = Value(enabled),
       version = Value(version),
       updatedAt = Value(updatedAt);
  static Insertable<FishingAutoPreferenceRow> custom({
    Expression<String>? ownerId,
    Expression<bool>? enabled,
    Expression<int>? version,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (enabled != null) 'enabled': enabled,
      if (version != null) 'version': version,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingAutoPreferencesCompanion copyWith({
    Value<String>? ownerId,
    Value<bool>? enabled,
    Value<int>? version,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return FishingAutoPreferencesCompanion(
      ownerId: ownerId ?? this.ownerId,
      enabled: enabled ?? this.enabled,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingAutoPreferencesCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('enabled: $enabled, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingAutoCandidatesTable extends FishingAutoCandidates
    with TableInfo<$FishingAutoCandidatesTable, FishingAutoCandidateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingAutoCandidatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, sessionId, version, payload];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_auto_candidates';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingAutoCandidateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, sessionId};
  @override
  FishingAutoCandidateRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingAutoCandidateRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $FishingAutoCandidatesTable createAlias(String alias) {
    return $FishingAutoCandidatesTable(attachedDatabase, alias);
  }
}

class FishingAutoCandidateRow extends DataClass
    implements Insertable<FishingAutoCandidateRow> {
  final String ownerId;
  final String sessionId;
  final int version;
  final String payload;
  const FishingAutoCandidateRow({
    required this.ownerId,
    required this.sessionId,
    required this.version,
    required this.payload,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['session_id'] = Variable<String>(sessionId);
    map['version'] = Variable<int>(version);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  FishingAutoCandidatesCompanion toCompanion(bool nullToAbsent) {
    return FishingAutoCandidatesCompanion(
      ownerId: Value(ownerId),
      sessionId: Value(sessionId),
      version: Value(version),
      payload: Value(payload),
    );
  }

  factory FishingAutoCandidateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingAutoCandidateRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      version: serializer.fromJson<int>(json['version']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'sessionId': serializer.toJson<String>(sessionId),
      'version': serializer.toJson<int>(version),
      'payload': serializer.toJson<String>(payload),
    };
  }

  FishingAutoCandidateRow copyWith({
    String? ownerId,
    String? sessionId,
    int? version,
    String? payload,
  }) => FishingAutoCandidateRow(
    ownerId: ownerId ?? this.ownerId,
    sessionId: sessionId ?? this.sessionId,
    version: version ?? this.version,
    payload: payload ?? this.payload,
  );
  FishingAutoCandidateRow copyWithCompanion(
    FishingAutoCandidatesCompanion data,
  ) {
    return FishingAutoCandidateRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      version: data.version.present ? data.version.value : this.version,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingAutoCandidateRow(')
          ..write('ownerId: $ownerId, ')
          ..write('sessionId: $sessionId, ')
          ..write('version: $version, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, sessionId, version, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingAutoCandidateRow &&
          other.ownerId == this.ownerId &&
          other.sessionId == this.sessionId &&
          other.version == this.version &&
          other.payload == this.payload);
}

class FishingAutoCandidatesCompanion
    extends UpdateCompanion<FishingAutoCandidateRow> {
  final Value<String> ownerId;
  final Value<String> sessionId;
  final Value<int> version;
  final Value<String> payload;
  final Value<int> rowid;
  const FishingAutoCandidatesCompanion({
    this.ownerId = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.version = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingAutoCandidatesCompanion.insert({
    required String ownerId,
    required String sessionId,
    required int version,
    required String payload,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       sessionId = Value(sessionId),
       version = Value(version),
       payload = Value(payload);
  static Insertable<FishingAutoCandidateRow> custom({
    Expression<String>? ownerId,
    Expression<String>? sessionId,
    Expression<int>? version,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (sessionId != null) 'session_id': sessionId,
      if (version != null) 'version': version,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingAutoCandidatesCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? sessionId,
    Value<int>? version,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return FishingAutoCandidatesCompanion(
      ownerId: ownerId ?? this.ownerId,
      sessionId: sessionId ?? this.sessionId,
      version: version ?? this.version,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingAutoCandidatesCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('sessionId: $sessionId, ')
          ..write('version: $version, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingCompletionEvidenceTable extends FishingCompletionEvidence
    with
        TableInfo<
          $FishingCompletionEvidenceTable,
          FishingCompletionEvidenceRow
        > {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingCompletionEvidenceTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, sessionId, payload];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_completion_evidence';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingCompletionEvidenceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, sessionId};
  @override
  FishingCompletionEvidenceRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingCompletionEvidenceRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $FishingCompletionEvidenceTable createAlias(String alias) {
    return $FishingCompletionEvidenceTable(attachedDatabase, alias);
  }
}

class FishingCompletionEvidenceRow extends DataClass
    implements Insertable<FishingCompletionEvidenceRow> {
  final String ownerId;
  final String sessionId;
  final String payload;
  const FishingCompletionEvidenceRow({
    required this.ownerId,
    required this.sessionId,
    required this.payload,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['session_id'] = Variable<String>(sessionId);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  FishingCompletionEvidenceCompanion toCompanion(bool nullToAbsent) {
    return FishingCompletionEvidenceCompanion(
      ownerId: Value(ownerId),
      sessionId: Value(sessionId),
      payload: Value(payload),
    );
  }

  factory FishingCompletionEvidenceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingCompletionEvidenceRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'sessionId': serializer.toJson<String>(sessionId),
      'payload': serializer.toJson<String>(payload),
    };
  }

  FishingCompletionEvidenceRow copyWith({
    String? ownerId,
    String? sessionId,
    String? payload,
  }) => FishingCompletionEvidenceRow(
    ownerId: ownerId ?? this.ownerId,
    sessionId: sessionId ?? this.sessionId,
    payload: payload ?? this.payload,
  );
  FishingCompletionEvidenceRow copyWithCompanion(
    FishingCompletionEvidenceCompanion data,
  ) {
    return FishingCompletionEvidenceRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingCompletionEvidenceRow(')
          ..write('ownerId: $ownerId, ')
          ..write('sessionId: $sessionId, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, sessionId, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingCompletionEvidenceRow &&
          other.ownerId == this.ownerId &&
          other.sessionId == this.sessionId &&
          other.payload == this.payload);
}

class FishingCompletionEvidenceCompanion
    extends UpdateCompanion<FishingCompletionEvidenceRow> {
  final Value<String> ownerId;
  final Value<String> sessionId;
  final Value<String> payload;
  final Value<int> rowid;
  const FishingCompletionEvidenceCompanion({
    this.ownerId = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingCompletionEvidenceCompanion.insert({
    required String ownerId,
    required String sessionId,
    required String payload,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       sessionId = Value(sessionId),
       payload = Value(payload);
  static Insertable<FishingCompletionEvidenceRow> custom({
    Expression<String>? ownerId,
    Expression<String>? sessionId,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (sessionId != null) 'session_id': sessionId,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingCompletionEvidenceCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? sessionId,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return FishingCompletionEvidenceCompanion(
      ownerId: ownerId ?? this.ownerId,
      sessionId: sessionId ?? this.sessionId,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingCompletionEvidenceCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('sessionId: $sessionId, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingPlacePhotosTable extends FishingPlacePhotos
    with TableInfo<$FishingPlacePhotosTable, FishingPlacePhotoRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingPlacePhotosTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mediaIdMeta = const VerificationMeta(
    'mediaId',
  );
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
    'media_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedMeta = const VerificationMeta(
    'deleted',
  );
  @override
  late final GeneratedColumn<bool> deleted = GeneratedColumn<bool>(
    'deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("deleted" IN (0, 1))',
    ),
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    id,
    sessionId,
    mediaId,
    version,
    deleted,
    payload,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_place_photos';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingPlacePhotoRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(
        _mediaIdMeta,
        mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta),
      );
    } else if (isInserting) {
      context.missing(_mediaIdMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('deleted')) {
      context.handle(
        _deletedMeta,
        deleted.isAcceptableOrUnknown(data['deleted']!, _deletedMeta),
      );
    } else if (isInserting) {
      context.missing(_deletedMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  FishingPlacePhotoRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingPlacePhotoRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      mediaId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}media_id'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      deleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}deleted'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $FishingPlacePhotosTable createAlias(String alias) {
    return $FishingPlacePhotosTable(attachedDatabase, alias);
  }
}

class FishingPlacePhotoRow extends DataClass
    implements Insertable<FishingPlacePhotoRow> {
  final String ownerId;
  final String id;
  final String sessionId;
  final String mediaId;
  final int version;
  final bool deleted;
  final String payload;
  const FishingPlacePhotoRow({
    required this.ownerId,
    required this.id,
    required this.sessionId,
    required this.mediaId,
    required this.version,
    required this.deleted,
    required this.payload,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['session_id'] = Variable<String>(sessionId);
    map['media_id'] = Variable<String>(mediaId);
    map['version'] = Variable<int>(version);
    map['deleted'] = Variable<bool>(deleted);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  FishingPlacePhotosCompanion toCompanion(bool nullToAbsent) {
    return FishingPlacePhotosCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      sessionId: Value(sessionId),
      mediaId: Value(mediaId),
      version: Value(version),
      deleted: Value(deleted),
      payload: Value(payload),
    );
  }

  factory FishingPlacePhotoRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingPlacePhotoRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      sessionId: serializer.fromJson<String>(json['sessionId']),
      mediaId: serializer.fromJson<String>(json['mediaId']),
      version: serializer.fromJson<int>(json['version']),
      deleted: serializer.fromJson<bool>(json['deleted']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'sessionId': serializer.toJson<String>(sessionId),
      'mediaId': serializer.toJson<String>(mediaId),
      'version': serializer.toJson<int>(version),
      'deleted': serializer.toJson<bool>(deleted),
      'payload': serializer.toJson<String>(payload),
    };
  }

  FishingPlacePhotoRow copyWith({
    String? ownerId,
    String? id,
    String? sessionId,
    String? mediaId,
    int? version,
    bool? deleted,
    String? payload,
  }) => FishingPlacePhotoRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    sessionId: sessionId ?? this.sessionId,
    mediaId: mediaId ?? this.mediaId,
    version: version ?? this.version,
    deleted: deleted ?? this.deleted,
    payload: payload ?? this.payload,
  );
  FishingPlacePhotoRow copyWithCompanion(FishingPlacePhotosCompanion data) {
    return FishingPlacePhotoRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      version: data.version.present ? data.version.value : this.version,
      deleted: data.deleted.present ? data.deleted.value : this.deleted,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingPlacePhotoRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('mediaId: $mediaId, ')
          ..write('version: $version, ')
          ..write('deleted: $deleted, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerId, id, sessionId, mediaId, version, deleted, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingPlacePhotoRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.sessionId == this.sessionId &&
          other.mediaId == this.mediaId &&
          other.version == this.version &&
          other.deleted == this.deleted &&
          other.payload == this.payload);
}

class FishingPlacePhotosCompanion
    extends UpdateCompanion<FishingPlacePhotoRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> sessionId;
  final Value<String> mediaId;
  final Value<int> version;
  final Value<bool> deleted;
  final Value<String> payload;
  final Value<int> rowid;
  const FishingPlacePhotosCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.sessionId = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.version = const Value.absent(),
    this.deleted = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingPlacePhotosCompanion.insert({
    required String ownerId,
    required String id,
    required String sessionId,
    required String mediaId,
    required int version,
    required bool deleted,
    required String payload,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       sessionId = Value(sessionId),
       mediaId = Value(mediaId),
       version = Value(version),
       deleted = Value(deleted),
       payload = Value(payload);
  static Insertable<FishingPlacePhotoRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? sessionId,
    Expression<String>? mediaId,
    Expression<int>? version,
    Expression<bool>? deleted,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (sessionId != null) 'session_id': sessionId,
      if (mediaId != null) 'media_id': mediaId,
      if (version != null) 'version': version,
      if (deleted != null) 'deleted': deleted,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingPlacePhotosCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? sessionId,
    Value<String>? mediaId,
    Value<int>? version,
    Value<bool>? deleted,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return FishingPlacePhotosCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      mediaId: mediaId ?? this.mediaId,
      version: version ?? this.version,
      deleted: deleted ?? this.deleted,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (deleted.present) {
      map['deleted'] = Variable<bool>(deleted.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingPlacePhotosCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('sessionId: $sessionId, ')
          ..write('mediaId: $mediaId, ')
          ..write('version: $version, ')
          ..write('deleted: $deleted, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingCameraPosesTable extends FishingCameraPoses
    with TableInfo<$FishingCameraPosesTable, FishingCameraPoseRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingCameraPosesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _photoIdMeta = const VerificationMeta(
    'photoId',
  );
  @override
  late final GeneratedColumn<String> photoId = GeneratedColumn<String>(
    'photo_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, photoId, payload];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_camera_poses';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingCameraPoseRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('photo_id')) {
      context.handle(
        _photoIdMeta,
        photoId.isAcceptableOrUnknown(data['photo_id']!, _photoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_photoIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, photoId};
  @override
  FishingCameraPoseRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingCameraPoseRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      photoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}photo_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $FishingCameraPosesTable createAlias(String alias) {
    return $FishingCameraPosesTable(attachedDatabase, alias);
  }
}

class FishingCameraPoseRow extends DataClass
    implements Insertable<FishingCameraPoseRow> {
  final String ownerId;
  final String photoId;
  final String payload;
  const FishingCameraPoseRow({
    required this.ownerId,
    required this.photoId,
    required this.payload,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['photo_id'] = Variable<String>(photoId);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  FishingCameraPosesCompanion toCompanion(bool nullToAbsent) {
    return FishingCameraPosesCompanion(
      ownerId: Value(ownerId),
      photoId: Value(photoId),
      payload: Value(payload),
    );
  }

  factory FishingCameraPoseRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingCameraPoseRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      photoId: serializer.fromJson<String>(json['photoId']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'photoId': serializer.toJson<String>(photoId),
      'payload': serializer.toJson<String>(payload),
    };
  }

  FishingCameraPoseRow copyWith({
    String? ownerId,
    String? photoId,
    String? payload,
  }) => FishingCameraPoseRow(
    ownerId: ownerId ?? this.ownerId,
    photoId: photoId ?? this.photoId,
    payload: payload ?? this.payload,
  );
  FishingCameraPoseRow copyWithCompanion(FishingCameraPosesCompanion data) {
    return FishingCameraPoseRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      photoId: data.photoId.present ? data.photoId.value : this.photoId,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingCameraPoseRow(')
          ..write('ownerId: $ownerId, ')
          ..write('photoId: $photoId, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, photoId, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingCameraPoseRow &&
          other.ownerId == this.ownerId &&
          other.photoId == this.photoId &&
          other.payload == this.payload);
}

class FishingCameraPosesCompanion
    extends UpdateCompanion<FishingCameraPoseRow> {
  final Value<String> ownerId;
  final Value<String> photoId;
  final Value<String> payload;
  final Value<int> rowid;
  const FishingCameraPosesCompanion({
    this.ownerId = const Value.absent(),
    this.photoId = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingCameraPosesCompanion.insert({
    required String ownerId,
    required String photoId,
    required String payload,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       photoId = Value(photoId),
       payload = Value(payload);
  static Insertable<FishingCameraPoseRow> custom({
    Expression<String>? ownerId,
    Expression<String>? photoId,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (photoId != null) 'photo_id': photoId,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingCameraPosesCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? photoId,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return FishingCameraPosesCompanion(
      ownerId: ownerId ?? this.ownerId,
      photoId: photoId ?? this.photoId,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (photoId.present) {
      map['photo_id'] = Variable<String>(photoId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingCameraPosesCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('photoId: $photoId, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PhotoAnalysesTable extends PhotoAnalyses
    with TableInfo<$PhotoAnalysesTable, PhotoAnalysisRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PhotoAnalysesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, id, payload, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'photo_analyses';
  @override
  VerificationContext validateIntegrity(
    Insertable<PhotoAnalysisRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, id};
  @override
  PhotoAnalysisRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PhotoAnalysisRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PhotoAnalysesTable createAlias(String alias) {
    return $PhotoAnalysesTable(attachedDatabase, alias);
  }
}

class PhotoAnalysisRow extends DataClass
    implements Insertable<PhotoAnalysisRow> {
  final String ownerId;
  final String id;
  final String payload;
  final DateTime updatedAt;
  const PhotoAnalysisRow({
    required this.ownerId,
    required this.id,
    required this.payload,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['id'] = Variable<String>(id);
    map['payload'] = Variable<String>(payload);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  PhotoAnalysesCompanion toCompanion(bool nullToAbsent) {
    return PhotoAnalysesCompanion(
      ownerId: Value(ownerId),
      id: Value(id),
      payload: Value(payload),
      updatedAt: Value(updatedAt),
    );
  }

  factory PhotoAnalysisRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PhotoAnalysisRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      id: serializer.fromJson<String>(json['id']),
      payload: serializer.fromJson<String>(json['payload']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'id': serializer.toJson<String>(id),
      'payload': serializer.toJson<String>(payload),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  PhotoAnalysisRow copyWith({
    String? ownerId,
    String? id,
    String? payload,
    DateTime? updatedAt,
  }) => PhotoAnalysisRow(
    ownerId: ownerId ?? this.ownerId,
    id: id ?? this.id,
    payload: payload ?? this.payload,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PhotoAnalysisRow copyWithCompanion(PhotoAnalysesCompanion data) {
    return PhotoAnalysisRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      id: data.id.present ? data.id.value : this.id,
      payload: data.payload.present ? data.payload.value : this.payload,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PhotoAnalysisRow(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, id, payload, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PhotoAnalysisRow &&
          other.ownerId == this.ownerId &&
          other.id == this.id &&
          other.payload == this.payload &&
          other.updatedAt == this.updatedAt);
}

class PhotoAnalysesCompanion extends UpdateCompanion<PhotoAnalysisRow> {
  final Value<String> ownerId;
  final Value<String> id;
  final Value<String> payload;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const PhotoAnalysesCompanion({
    this.ownerId = const Value.absent(),
    this.id = const Value.absent(),
    this.payload = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PhotoAnalysesCompanion.insert({
    required String ownerId,
    required String id,
    required String payload,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       id = Value(id),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<PhotoAnalysisRow> custom({
    Expression<String>? ownerId,
    Expression<String>? id,
    Expression<String>? payload,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (id != null) 'id': id,
      if (payload != null) 'payload': payload,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PhotoAnalysesCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? id,
    Value<String>? payload,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return PhotoAnalysesCompanion(
      ownerId: ownerId ?? this.ownerId,
      id: id ?? this.id,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PhotoAnalysesCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('id: $id, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingSyncRecordsTable extends FishingSyncRecords
    with TableInfo<$FishingSyncRecordsTable, FishingSyncRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingSyncRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
    'entity',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordIdMeta = const VerificationMeta(
    'recordId',
  );
  @override
  late final GeneratedColumn<String> recordId = GeneratedColumn<String>(
    'record_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baselineMeta = const VerificationMeta(
    'baseline',
  );
  @override
  late final GeneratedColumn<String> baseline = GeneratedColumn<String>(
    'baseline',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _serverVersionMeta = const VerificationMeta(
    'serverVersion',
  );
  @override
  late final GeneratedColumn<int> serverVersion = GeneratedColumn<int>(
    'server_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dirtyMeta = const VerificationMeta('dirty');
  @override
  late final GeneratedColumn<bool> dirty = GeneratedColumn<bool>(
    'dirty',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("dirty" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _opIdMeta = const VerificationMeta('opId');
  @override
  late final GeneratedColumn<String> opId = GeneratedColumn<String>(
    'op_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sentPayloadMeta = const VerificationMeta(
    'sentPayload',
  );
  @override
  late final GeneratedColumn<String> sentPayload = GeneratedColumn<String>(
    'sent_payload',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _conflictMeta = const VerificationMeta(
    'conflict',
  );
  @override
  late final GeneratedColumn<String> conflict = GeneratedColumn<String>(
    'conflict',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _failureHistoryMeta = const VerificationMeta(
    'failureHistory',
  );
  @override
  late final GeneratedColumn<String> failureHistory = GeneratedColumn<String>(
    'failure_history',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    entity,
    recordId,
    payload,
    baseline,
    serverVersion,
    dirty,
    opId,
    sentPayload,
    conflict,
    failureHistory,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_sync_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingSyncRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('entity')) {
      context.handle(
        _entityMeta,
        entity.isAcceptableOrUnknown(data['entity']!, _entityMeta),
      );
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('record_id')) {
      context.handle(
        _recordIdMeta,
        recordId.isAcceptableOrUnknown(data['record_id']!, _recordIdMeta),
      );
    } else if (isInserting) {
      context.missing(_recordIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('baseline')) {
      context.handle(
        _baselineMeta,
        baseline.isAcceptableOrUnknown(data['baseline']!, _baselineMeta),
      );
    }
    if (data.containsKey('server_version')) {
      context.handle(
        _serverVersionMeta,
        serverVersion.isAcceptableOrUnknown(
          data['server_version']!,
          _serverVersionMeta,
        ),
      );
    }
    if (data.containsKey('dirty')) {
      context.handle(
        _dirtyMeta,
        dirty.isAcceptableOrUnknown(data['dirty']!, _dirtyMeta),
      );
    }
    if (data.containsKey('op_id')) {
      context.handle(
        _opIdMeta,
        opId.isAcceptableOrUnknown(data['op_id']!, _opIdMeta),
      );
    }
    if (data.containsKey('sent_payload')) {
      context.handle(
        _sentPayloadMeta,
        sentPayload.isAcceptableOrUnknown(
          data['sent_payload']!,
          _sentPayloadMeta,
        ),
      );
    }
    if (data.containsKey('conflict')) {
      context.handle(
        _conflictMeta,
        conflict.isAcceptableOrUnknown(data['conflict']!, _conflictMeta),
      );
    }
    if (data.containsKey('failure_history')) {
      context.handle(
        _failureHistoryMeta,
        failureHistory.isAcceptableOrUnknown(
          data['failure_history']!,
          _failureHistoryMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, entity, recordId};
  @override
  FishingSyncRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingSyncRecordRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      entity: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity'],
      )!,
      recordId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      baseline: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}baseline'],
      ),
      serverVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}server_version'],
      ),
      dirty: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}dirty'],
      )!,
      opId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}op_id'],
      ),
      sentPayload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sent_payload'],
      ),
      conflict: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conflict'],
      ),
      failureHistory: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}failure_history'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $FishingSyncRecordsTable createAlias(String alias) {
    return $FishingSyncRecordsTable(attachedDatabase, alias);
  }
}

class FishingSyncRecordRow extends DataClass
    implements Insertable<FishingSyncRecordRow> {
  final String ownerId;
  final String entity;
  final String recordId;
  final String payload;
  final String? baseline;
  final int? serverVersion;
  final bool dirty;
  final String? opId;
  final String? sentPayload;
  final String? conflict;
  final String failureHistory;
  final DateTime updatedAt;
  const FishingSyncRecordRow({
    required this.ownerId,
    required this.entity,
    required this.recordId,
    required this.payload,
    this.baseline,
    this.serverVersion,
    required this.dirty,
    this.opId,
    this.sentPayload,
    this.conflict,
    required this.failureHistory,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['entity'] = Variable<String>(entity);
    map['record_id'] = Variable<String>(recordId);
    map['payload'] = Variable<String>(payload);
    if (!nullToAbsent || baseline != null) {
      map['baseline'] = Variable<String>(baseline);
    }
    if (!nullToAbsent || serverVersion != null) {
      map['server_version'] = Variable<int>(serverVersion);
    }
    map['dirty'] = Variable<bool>(dirty);
    if (!nullToAbsent || opId != null) {
      map['op_id'] = Variable<String>(opId);
    }
    if (!nullToAbsent || sentPayload != null) {
      map['sent_payload'] = Variable<String>(sentPayload);
    }
    if (!nullToAbsent || conflict != null) {
      map['conflict'] = Variable<String>(conflict);
    }
    map['failure_history'] = Variable<String>(failureHistory);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  FishingSyncRecordsCompanion toCompanion(bool nullToAbsent) {
    return FishingSyncRecordsCompanion(
      ownerId: Value(ownerId),
      entity: Value(entity),
      recordId: Value(recordId),
      payload: Value(payload),
      baseline: baseline == null && nullToAbsent
          ? const Value.absent()
          : Value(baseline),
      serverVersion: serverVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(serverVersion),
      dirty: Value(dirty),
      opId: opId == null && nullToAbsent ? const Value.absent() : Value(opId),
      sentPayload: sentPayload == null && nullToAbsent
          ? const Value.absent()
          : Value(sentPayload),
      conflict: conflict == null && nullToAbsent
          ? const Value.absent()
          : Value(conflict),
      failureHistory: Value(failureHistory),
      updatedAt: Value(updatedAt),
    );
  }

  factory FishingSyncRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingSyncRecordRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      entity: serializer.fromJson<String>(json['entity']),
      recordId: serializer.fromJson<String>(json['recordId']),
      payload: serializer.fromJson<String>(json['payload']),
      baseline: serializer.fromJson<String?>(json['baseline']),
      serverVersion: serializer.fromJson<int?>(json['serverVersion']),
      dirty: serializer.fromJson<bool>(json['dirty']),
      opId: serializer.fromJson<String?>(json['opId']),
      sentPayload: serializer.fromJson<String?>(json['sentPayload']),
      conflict: serializer.fromJson<String?>(json['conflict']),
      failureHistory: serializer.fromJson<String>(json['failureHistory']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'entity': serializer.toJson<String>(entity),
      'recordId': serializer.toJson<String>(recordId),
      'payload': serializer.toJson<String>(payload),
      'baseline': serializer.toJson<String?>(baseline),
      'serverVersion': serializer.toJson<int?>(serverVersion),
      'dirty': serializer.toJson<bool>(dirty),
      'opId': serializer.toJson<String?>(opId),
      'sentPayload': serializer.toJson<String?>(sentPayload),
      'conflict': serializer.toJson<String?>(conflict),
      'failureHistory': serializer.toJson<String>(failureHistory),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  FishingSyncRecordRow copyWith({
    String? ownerId,
    String? entity,
    String? recordId,
    String? payload,
    Value<String?> baseline = const Value.absent(),
    Value<int?> serverVersion = const Value.absent(),
    bool? dirty,
    Value<String?> opId = const Value.absent(),
    Value<String?> sentPayload = const Value.absent(),
    Value<String?> conflict = const Value.absent(),
    String? failureHistory,
    DateTime? updatedAt,
  }) => FishingSyncRecordRow(
    ownerId: ownerId ?? this.ownerId,
    entity: entity ?? this.entity,
    recordId: recordId ?? this.recordId,
    payload: payload ?? this.payload,
    baseline: baseline.present ? baseline.value : this.baseline,
    serverVersion: serverVersion.present
        ? serverVersion.value
        : this.serverVersion,
    dirty: dirty ?? this.dirty,
    opId: opId.present ? opId.value : this.opId,
    sentPayload: sentPayload.present ? sentPayload.value : this.sentPayload,
    conflict: conflict.present ? conflict.value : this.conflict,
    failureHistory: failureHistory ?? this.failureHistory,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  FishingSyncRecordRow copyWithCompanion(FishingSyncRecordsCompanion data) {
    return FishingSyncRecordRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      entity: data.entity.present ? data.entity.value : this.entity,
      recordId: data.recordId.present ? data.recordId.value : this.recordId,
      payload: data.payload.present ? data.payload.value : this.payload,
      baseline: data.baseline.present ? data.baseline.value : this.baseline,
      serverVersion: data.serverVersion.present
          ? data.serverVersion.value
          : this.serverVersion,
      dirty: data.dirty.present ? data.dirty.value : this.dirty,
      opId: data.opId.present ? data.opId.value : this.opId,
      sentPayload: data.sentPayload.present
          ? data.sentPayload.value
          : this.sentPayload,
      conflict: data.conflict.present ? data.conflict.value : this.conflict,
      failureHistory: data.failureHistory.present
          ? data.failureHistory.value
          : this.failureHistory,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingSyncRecordRow(')
          ..write('ownerId: $ownerId, ')
          ..write('entity: $entity, ')
          ..write('recordId: $recordId, ')
          ..write('payload: $payload, ')
          ..write('baseline: $baseline, ')
          ..write('serverVersion: $serverVersion, ')
          ..write('dirty: $dirty, ')
          ..write('opId: $opId, ')
          ..write('sentPayload: $sentPayload, ')
          ..write('conflict: $conflict, ')
          ..write('failureHistory: $failureHistory, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    ownerId,
    entity,
    recordId,
    payload,
    baseline,
    serverVersion,
    dirty,
    opId,
    sentPayload,
    conflict,
    failureHistory,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingSyncRecordRow &&
          other.ownerId == this.ownerId &&
          other.entity == this.entity &&
          other.recordId == this.recordId &&
          other.payload == this.payload &&
          other.baseline == this.baseline &&
          other.serverVersion == this.serverVersion &&
          other.dirty == this.dirty &&
          other.opId == this.opId &&
          other.sentPayload == this.sentPayload &&
          other.conflict == this.conflict &&
          other.failureHistory == this.failureHistory &&
          other.updatedAt == this.updatedAt);
}

class FishingSyncRecordsCompanion
    extends UpdateCompanion<FishingSyncRecordRow> {
  final Value<String> ownerId;
  final Value<String> entity;
  final Value<String> recordId;
  final Value<String> payload;
  final Value<String?> baseline;
  final Value<int?> serverVersion;
  final Value<bool> dirty;
  final Value<String?> opId;
  final Value<String?> sentPayload;
  final Value<String?> conflict;
  final Value<String> failureHistory;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const FishingSyncRecordsCompanion({
    this.ownerId = const Value.absent(),
    this.entity = const Value.absent(),
    this.recordId = const Value.absent(),
    this.payload = const Value.absent(),
    this.baseline = const Value.absent(),
    this.serverVersion = const Value.absent(),
    this.dirty = const Value.absent(),
    this.opId = const Value.absent(),
    this.sentPayload = const Value.absent(),
    this.conflict = const Value.absent(),
    this.failureHistory = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingSyncRecordsCompanion.insert({
    required String ownerId,
    required String entity,
    required String recordId,
    required String payload,
    this.baseline = const Value.absent(),
    this.serverVersion = const Value.absent(),
    this.dirty = const Value.absent(),
    this.opId = const Value.absent(),
    this.sentPayload = const Value.absent(),
    this.conflict = const Value.absent(),
    this.failureHistory = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       entity = Value(entity),
       recordId = Value(recordId),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<FishingSyncRecordRow> custom({
    Expression<String>? ownerId,
    Expression<String>? entity,
    Expression<String>? recordId,
    Expression<String>? payload,
    Expression<String>? baseline,
    Expression<int>? serverVersion,
    Expression<bool>? dirty,
    Expression<String>? opId,
    Expression<String>? sentPayload,
    Expression<String>? conflict,
    Expression<String>? failureHistory,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (entity != null) 'entity': entity,
      if (recordId != null) 'record_id': recordId,
      if (payload != null) 'payload': payload,
      if (baseline != null) 'baseline': baseline,
      if (serverVersion != null) 'server_version': serverVersion,
      if (dirty != null) 'dirty': dirty,
      if (opId != null) 'op_id': opId,
      if (sentPayload != null) 'sent_payload': sentPayload,
      if (conflict != null) 'conflict': conflict,
      if (failureHistory != null) 'failure_history': failureHistory,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingSyncRecordsCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? entity,
    Value<String>? recordId,
    Value<String>? payload,
    Value<String?>? baseline,
    Value<int?>? serverVersion,
    Value<bool>? dirty,
    Value<String?>? opId,
    Value<String?>? sentPayload,
    Value<String?>? conflict,
    Value<String>? failureHistory,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return FishingSyncRecordsCompanion(
      ownerId: ownerId ?? this.ownerId,
      entity: entity ?? this.entity,
      recordId: recordId ?? this.recordId,
      payload: payload ?? this.payload,
      baseline: baseline ?? this.baseline,
      serverVersion: serverVersion ?? this.serverVersion,
      dirty: dirty ?? this.dirty,
      opId: opId ?? this.opId,
      sentPayload: sentPayload ?? this.sentPayload,
      conflict: conflict ?? this.conflict,
      failureHistory: failureHistory ?? this.failureHistory,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (recordId.present) {
      map['record_id'] = Variable<String>(recordId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (baseline.present) {
      map['baseline'] = Variable<String>(baseline.value);
    }
    if (serverVersion.present) {
      map['server_version'] = Variable<int>(serverVersion.value);
    }
    if (dirty.present) {
      map['dirty'] = Variable<bool>(dirty.value);
    }
    if (opId.present) {
      map['op_id'] = Variable<String>(opId.value);
    }
    if (sentPayload.present) {
      map['sent_payload'] = Variable<String>(sentPayload.value);
    }
    if (conflict.present) {
      map['conflict'] = Variable<String>(conflict.value);
    }
    if (failureHistory.present) {
      map['failure_history'] = Variable<String>(failureHistory.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingSyncRecordsCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('entity: $entity, ')
          ..write('recordId: $recordId, ')
          ..write('payload: $payload, ')
          ..write('baseline: $baseline, ')
          ..write('serverVersion: $serverVersion, ')
          ..write('dirty: $dirty, ')
          ..write('opId: $opId, ')
          ..write('sentPayload: $sentPayload, ')
          ..write('conflict: $conflict, ')
          ..write('failureHistory: $failureHistory, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingSyncInboxTable extends FishingSyncInbox
    with TableInfo<$FishingSyncInboxTable, FishingSyncInboxRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingSyncInboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
    'entity',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordIdMeta = const VerificationMeta(
    'recordId',
  );
  @override
  late final GeneratedColumn<String> recordId = GeneratedColumn<String>(
    'record_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverVersionMeta = const VerificationMeta(
    'serverVersion',
  );
  @override
  late final GeneratedColumn<int> serverVersion = GeneratedColumn<int>(
    'server_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerId,
    entity,
    recordId,
    serverVersion,
    payload,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_sync_inbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingSyncInboxRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('entity')) {
      context.handle(
        _entityMeta,
        entity.isAcceptableOrUnknown(data['entity']!, _entityMeta),
      );
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('record_id')) {
      context.handle(
        _recordIdMeta,
        recordId.isAcceptableOrUnknown(data['record_id']!, _recordIdMeta),
      );
    } else if (isInserting) {
      context.missing(_recordIdMeta);
    }
    if (data.containsKey('server_version')) {
      context.handle(
        _serverVersionMeta,
        serverVersion.isAcceptableOrUnknown(
          data['server_version']!,
          _serverVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_serverVersionMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId, entity, recordId};
  @override
  FishingSyncInboxRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingSyncInboxRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      entity: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity'],
      )!,
      recordId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_id'],
      )!,
      serverVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}server_version'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $FishingSyncInboxTable createAlias(String alias) {
    return $FishingSyncInboxTable(attachedDatabase, alias);
  }
}

class FishingSyncInboxRow extends DataClass
    implements Insertable<FishingSyncInboxRow> {
  final String ownerId;
  final String entity;
  final String recordId;
  final int serverVersion;
  final String payload;
  const FishingSyncInboxRow({
    required this.ownerId,
    required this.entity,
    required this.recordId,
    required this.serverVersion,
    required this.payload,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['entity'] = Variable<String>(entity);
    map['record_id'] = Variable<String>(recordId);
    map['server_version'] = Variable<int>(serverVersion);
    map['payload'] = Variable<String>(payload);
    return map;
  }

  FishingSyncInboxCompanion toCompanion(bool nullToAbsent) {
    return FishingSyncInboxCompanion(
      ownerId: Value(ownerId),
      entity: Value(entity),
      recordId: Value(recordId),
      serverVersion: Value(serverVersion),
      payload: Value(payload),
    );
  }

  factory FishingSyncInboxRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingSyncInboxRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      entity: serializer.fromJson<String>(json['entity']),
      recordId: serializer.fromJson<String>(json['recordId']),
      serverVersion: serializer.fromJson<int>(json['serverVersion']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'entity': serializer.toJson<String>(entity),
      'recordId': serializer.toJson<String>(recordId),
      'serverVersion': serializer.toJson<int>(serverVersion),
      'payload': serializer.toJson<String>(payload),
    };
  }

  FishingSyncInboxRow copyWith({
    String? ownerId,
    String? entity,
    String? recordId,
    int? serverVersion,
    String? payload,
  }) => FishingSyncInboxRow(
    ownerId: ownerId ?? this.ownerId,
    entity: entity ?? this.entity,
    recordId: recordId ?? this.recordId,
    serverVersion: serverVersion ?? this.serverVersion,
    payload: payload ?? this.payload,
  );
  FishingSyncInboxRow copyWithCompanion(FishingSyncInboxCompanion data) {
    return FishingSyncInboxRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      entity: data.entity.present ? data.entity.value : this.entity,
      recordId: data.recordId.present ? data.recordId.value : this.recordId,
      serverVersion: data.serverVersion.present
          ? data.serverVersion.value
          : this.serverVersion,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingSyncInboxRow(')
          ..write('ownerId: $ownerId, ')
          ..write('entity: $entity, ')
          ..write('recordId: $recordId, ')
          ..write('serverVersion: $serverVersion, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerId, entity, recordId, serverVersion, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingSyncInboxRow &&
          other.ownerId == this.ownerId &&
          other.entity == this.entity &&
          other.recordId == this.recordId &&
          other.serverVersion == this.serverVersion &&
          other.payload == this.payload);
}

class FishingSyncInboxCompanion extends UpdateCompanion<FishingSyncInboxRow> {
  final Value<String> ownerId;
  final Value<String> entity;
  final Value<String> recordId;
  final Value<int> serverVersion;
  final Value<String> payload;
  final Value<int> rowid;
  const FishingSyncInboxCompanion({
    this.ownerId = const Value.absent(),
    this.entity = const Value.absent(),
    this.recordId = const Value.absent(),
    this.serverVersion = const Value.absent(),
    this.payload = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingSyncInboxCompanion.insert({
    required String ownerId,
    required String entity,
    required String recordId,
    required int serverVersion,
    required String payload,
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       entity = Value(entity),
       recordId = Value(recordId),
       serverVersion = Value(serverVersion),
       payload = Value(payload);
  static Insertable<FishingSyncInboxRow> custom({
    Expression<String>? ownerId,
    Expression<String>? entity,
    Expression<String>? recordId,
    Expression<int>? serverVersion,
    Expression<String>? payload,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (entity != null) 'entity': entity,
      if (recordId != null) 'record_id': recordId,
      if (serverVersion != null) 'server_version': serverVersion,
      if (payload != null) 'payload': payload,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingSyncInboxCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? entity,
    Value<String>? recordId,
    Value<int>? serverVersion,
    Value<String>? payload,
    Value<int>? rowid,
  }) {
    return FishingSyncInboxCompanion(
      ownerId: ownerId ?? this.ownerId,
      entity: entity ?? this.entity,
      recordId: recordId ?? this.recordId,
      serverVersion: serverVersion ?? this.serverVersion,
      payload: payload ?? this.payload,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (recordId.present) {
      map['record_id'] = Variable<String>(recordId.value);
    }
    if (serverVersion.present) {
      map['server_version'] = Variable<int>(serverVersion.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingSyncInboxCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('entity: $entity, ')
          ..write('recordId: $recordId, ')
          ..write('serverVersion: $serverVersion, ')
          ..write('payload: $payload, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FishingSyncOwnersTable extends FishingSyncOwners
    with TableInfo<$FishingSyncOwnersTable, FishingSyncOwnerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FishingSyncOwnersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baselineLoadedMeta = const VerificationMeta(
    'baselineLoaded',
  );
  @override
  late final GeneratedColumn<bool> baselineLoaded = GeneratedColumn<bool>(
    'baseline_loaded',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("baseline_loaded" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [ownerId, deviceId, baselineLoaded];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'fishing_sync_owners';
  @override
  VerificationContext validateIntegrity(
    Insertable<FishingSyncOwnerRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('baseline_loaded')) {
      context.handle(
        _baselineLoadedMeta,
        baselineLoaded.isAcceptableOrUnknown(
          data['baseline_loaded']!,
          _baselineLoadedMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerId};
  @override
  FishingSyncOwnerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FishingSyncOwnerRow(
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      baselineLoaded: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}baseline_loaded'],
      )!,
    );
  }

  @override
  $FishingSyncOwnersTable createAlias(String alias) {
    return $FishingSyncOwnersTable(attachedDatabase, alias);
  }
}

class FishingSyncOwnerRow extends DataClass
    implements Insertable<FishingSyncOwnerRow> {
  final String ownerId;
  final String deviceId;
  final bool baselineLoaded;
  const FishingSyncOwnerRow({
    required this.ownerId,
    required this.deviceId,
    required this.baselineLoaded,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_id'] = Variable<String>(ownerId);
    map['device_id'] = Variable<String>(deviceId);
    map['baseline_loaded'] = Variable<bool>(baselineLoaded);
    return map;
  }

  FishingSyncOwnersCompanion toCompanion(bool nullToAbsent) {
    return FishingSyncOwnersCompanion(
      ownerId: Value(ownerId),
      deviceId: Value(deviceId),
      baselineLoaded: Value(baselineLoaded),
    );
  }

  factory FishingSyncOwnerRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FishingSyncOwnerRow(
      ownerId: serializer.fromJson<String>(json['ownerId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      baselineLoaded: serializer.fromJson<bool>(json['baselineLoaded']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerId': serializer.toJson<String>(ownerId),
      'deviceId': serializer.toJson<String>(deviceId),
      'baselineLoaded': serializer.toJson<bool>(baselineLoaded),
    };
  }

  FishingSyncOwnerRow copyWith({
    String? ownerId,
    String? deviceId,
    bool? baselineLoaded,
  }) => FishingSyncOwnerRow(
    ownerId: ownerId ?? this.ownerId,
    deviceId: deviceId ?? this.deviceId,
    baselineLoaded: baselineLoaded ?? this.baselineLoaded,
  );
  FishingSyncOwnerRow copyWithCompanion(FishingSyncOwnersCompanion data) {
    return FishingSyncOwnerRow(
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      baselineLoaded: data.baselineLoaded.present
          ? data.baselineLoaded.value
          : this.baselineLoaded,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FishingSyncOwnerRow(')
          ..write('ownerId: $ownerId, ')
          ..write('deviceId: $deviceId, ')
          ..write('baselineLoaded: $baselineLoaded')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerId, deviceId, baselineLoaded);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FishingSyncOwnerRow &&
          other.ownerId == this.ownerId &&
          other.deviceId == this.deviceId &&
          other.baselineLoaded == this.baselineLoaded);
}

class FishingSyncOwnersCompanion extends UpdateCompanion<FishingSyncOwnerRow> {
  final Value<String> ownerId;
  final Value<String> deviceId;
  final Value<bool> baselineLoaded;
  final Value<int> rowid;
  const FishingSyncOwnersCompanion({
    this.ownerId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.baselineLoaded = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FishingSyncOwnersCompanion.insert({
    required String ownerId,
    required String deviceId,
    this.baselineLoaded = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerId = Value(ownerId),
       deviceId = Value(deviceId);
  static Insertable<FishingSyncOwnerRow> custom({
    Expression<String>? ownerId,
    Expression<String>? deviceId,
    Expression<bool>? baselineLoaded,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerId != null) 'owner_id': ownerId,
      if (deviceId != null) 'device_id': deviceId,
      if (baselineLoaded != null) 'baseline_loaded': baselineLoaded,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FishingSyncOwnersCompanion copyWith({
    Value<String>? ownerId,
    Value<String>? deviceId,
    Value<bool>? baselineLoaded,
    Value<int>? rowid,
  }) {
    return FishingSyncOwnersCompanion(
      ownerId: ownerId ?? this.ownerId,
      deviceId: deviceId ?? this.deviceId,
      baselineLoaded: baselineLoaded ?? this.baselineLoaded,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (baselineLoaded.present) {
      map['baseline_loaded'] = Variable<bool>(baselineLoaded.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FishingSyncOwnersCompanion(')
          ..write('ownerId: $ownerId, ')
          ..write('deviceId: $deviceId, ')
          ..write('baselineLoaded: $baselineLoaded, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ReliefSnapshotCachesTable reliefSnapshotCaches =
      $ReliefSnapshotCachesTable(this);
  late final $RecommendationFeedbackTable recommendationFeedback =
      $RecommendationFeedbackTable(this);
  late final $SyncStateTable syncState = $SyncStateTable(this);
  late final $OutboxTable outbox = $OutboxTable(this);
  late final $ProfilesTable profiles = $ProfilesTable(this);
  late final $PreferencesTable preferences = $PreferencesTable(this);
  late final $WeatherSnapshotsTable weatherSnapshots = $WeatherSnapshotsTable(
    this,
  );
  late final $WaterbodyCardsTable waterbodyCards = $WaterbodyCardsTable(this);
  late final $FavoriteWaterbodiesTable favoriteWaterbodies =
      $FavoriteWaterbodiesTable(this);
  late final $CachedImagesTable cachedImages = $CachedImagesTable(this);
  late final $ActivityChecksTable activityChecks = $ActivityChecksTable(this);
  late final $WaterbodyFishSnapshotsTable waterbodyFishSnapshots =
      $WaterbodyFishSnapshotsTable(this);
  late final $RecommendationSnapshotsTable recommendationSnapshots =
      $RecommendationSnapshotsTable(this);
  late final $RecommendationRequestsTable recommendationRequests =
      $RecommendationRequestsTable(this);
  late final $WaterbodyTravelSnapshotsTable waterbodyTravelSnapshots =
      $WaterbodyTravelSnapshotsTable(this);
  late final $TripDraftsTable tripDrafts = $TripDraftsTable(this);
  late final $TripFactSnapshotsTable tripFactSnapshots =
      $TripFactSnapshotsTable(this);
  late final $TackleItemsTable tackleItems = $TackleItemsTable(this);
  late final $TackleMediaIntentsTable tackleMediaIntents =
      $TackleMediaIntentsTable(this);
  late final $TackleRecognitionsTable tackleRecognitions =
      $TackleRecognitionsTable(this);
  late final $FishRecognitionsTable fishRecognitions = $FishRecognitionsTable(
    this,
  );
  late final $FishRecognitionReviewsTable fishRecognitionReviews =
      $FishRecognitionReviewsTable(this);
  late final $SpeciesCatalogSnapshotsTable speciesCatalogSnapshots =
      $SpeciesCatalogSnapshotsTable(this);
  late final $SpeciesTaxaTable speciesTaxa = $SpeciesTaxaTable(this);
  late final $SpeciesCatalogStateTable speciesCatalogState =
      $SpeciesCatalogStateTable(this);
  late final $TackleCategoryCatalogsTable tackleCategoryCatalogs =
      $TackleCategoryCatalogsTable(this);
  late final $FishingSessionsTable fishingSessions = $FishingSessionsTable(
    this,
  );
  late final $FishingEventsTable fishingEvents = $FishingEventsTable(this);
  late final $CatchDetailsTable catchDetails = $CatchDetailsTable(this);
  late final $CatchPhotoLinksTable catchPhotoLinks = $CatchPhotoLinksTable(
    this,
  );
  late final $MediaDeletionGuardsTable mediaDeletionGuards =
      $MediaDeletionGuardsTable(this);
  late final $FishingAutoPreferencesTable fishingAutoPreferences =
      $FishingAutoPreferencesTable(this);
  late final $FishingAutoCandidatesTable fishingAutoCandidates =
      $FishingAutoCandidatesTable(this);
  late final $FishingCompletionEvidenceTable fishingCompletionEvidence =
      $FishingCompletionEvidenceTable(this);
  late final $FishingPlacePhotosTable fishingPlacePhotos =
      $FishingPlacePhotosTable(this);
  late final $FishingCameraPosesTable fishingCameraPoses =
      $FishingCameraPosesTable(this);
  late final $PhotoAnalysesTable photoAnalyses = $PhotoAnalysesTable(this);
  late final $FishingSyncRecordsTable fishingSyncRecords =
      $FishingSyncRecordsTable(this);
  late final $FishingSyncInboxTable fishingSyncInbox = $FishingSyncInboxTable(
    this,
  );
  late final $FishingSyncOwnersTable fishingSyncOwners =
      $FishingSyncOwnersTable(this);
  late final Index speciesTaxaSearchOrder = Index(
    'species_taxa_search_order',
    'CREATE INDEX species_taxa_search_order ON species_taxa (snapshot_id, search_text, id)',
  );
  late final Index fishingSessionsOneActiveOwner = Index(
    'fishing_sessions_one_active_owner',
    'CREATE UNIQUE INDEX fishing_sessions_one_active_owner ON fishing_sessions (owner_id) WHERE status = \'active\'',
  );
  late final Index fishingEventsSessionOrdinal = Index(
    'fishing_events_session_ordinal',
    'CREATE INDEX fishing_events_session_ordinal ON fishing_events (owner_id, session_id, local_ordinal)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    reliefSnapshotCaches,
    recommendationFeedback,
    syncState,
    outbox,
    profiles,
    preferences,
    weatherSnapshots,
    waterbodyCards,
    favoriteWaterbodies,
    cachedImages,
    activityChecks,
    waterbodyFishSnapshots,
    recommendationSnapshots,
    recommendationRequests,
    waterbodyTravelSnapshots,
    tripDrafts,
    tripFactSnapshots,
    tackleItems,
    tackleMediaIntents,
    tackleRecognitions,
    fishRecognitions,
    fishRecognitionReviews,
    speciesCatalogSnapshots,
    speciesTaxa,
    speciesCatalogState,
    tackleCategoryCatalogs,
    fishingSessions,
    fishingEvents,
    catchDetails,
    catchPhotoLinks,
    mediaDeletionGuards,
    fishingAutoPreferences,
    fishingAutoCandidates,
    fishingCompletionEvidence,
    fishingPlacePhotos,
    fishingCameraPoses,
    photoAnalyses,
    fishingSyncRecords,
    fishingSyncInbox,
    fishingSyncOwners,
    speciesTaxaSearchOrder,
    fishingSessionsOneActiveOwner,
    fishingEventsSessionOrdinal,
  ];
  @override
  DriftDatabaseOptions get options =>
      const DriftDatabaseOptions(storeDateTimeAsText: true);
}

typedef $$ReliefSnapshotCachesTableCreateCompanionBuilder =
    ReliefSnapshotCachesCompanion Function({
      required String waterbodyId,
      required String datasetId,
      Value<String> scopeKey,
      required String payload,
      required String payloadSha256,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$ReliefSnapshotCachesTableUpdateCompanionBuilder =
    ReliefSnapshotCachesCompanion Function({
      Value<String> waterbodyId,
      Value<String> datasetId,
      Value<String> scopeKey,
      Value<String> payload,
      Value<String> payloadSha256,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$ReliefSnapshotCachesTableFilterComposer
    extends Composer<_$AppDatabase, $ReliefSnapshotCachesTable> {
  $$ReliefSnapshotCachesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get datasetId => $composableBuilder(
    column: $table.datasetId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scopeKey => $composableBuilder(
    column: $table.scopeKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadSha256 => $composableBuilder(
    column: $table.payloadSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReliefSnapshotCachesTableOrderingComposer
    extends Composer<_$AppDatabase, $ReliefSnapshotCachesTable> {
  $$ReliefSnapshotCachesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get datasetId => $composableBuilder(
    column: $table.datasetId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scopeKey => $composableBuilder(
    column: $table.scopeKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadSha256 => $composableBuilder(
    column: $table.payloadSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReliefSnapshotCachesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ReliefSnapshotCachesTable> {
  $$ReliefSnapshotCachesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get datasetId =>
      $composableBuilder(column: $table.datasetId, builder: (column) => column);

  GeneratedColumn<String> get scopeKey =>
      $composableBuilder(column: $table.scopeKey, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get payloadSha256 => $composableBuilder(
    column: $table.payloadSha256,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$ReliefSnapshotCachesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ReliefSnapshotCachesTable,
          ReliefSnapshotCache,
          $$ReliefSnapshotCachesTableFilterComposer,
          $$ReliefSnapshotCachesTableOrderingComposer,
          $$ReliefSnapshotCachesTableAnnotationComposer,
          $$ReliefSnapshotCachesTableCreateCompanionBuilder,
          $$ReliefSnapshotCachesTableUpdateCompanionBuilder,
          (
            ReliefSnapshotCache,
            BaseReferences<
              _$AppDatabase,
              $ReliefSnapshotCachesTable,
              ReliefSnapshotCache
            >,
          ),
          ReliefSnapshotCache,
          PrefetchHooks Function()
        > {
  $$ReliefSnapshotCachesTableTableManager(
    _$AppDatabase db,
    $ReliefSnapshotCachesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReliefSnapshotCachesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReliefSnapshotCachesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ReliefSnapshotCachesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> waterbodyId = const Value.absent(),
                Value<String> datasetId = const Value.absent(),
                Value<String> scopeKey = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<String> payloadSha256 = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReliefSnapshotCachesCompanion(
                waterbodyId: waterbodyId,
                datasetId: datasetId,
                scopeKey: scopeKey,
                payload: payload,
                payloadSha256: payloadSha256,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String waterbodyId,
                required String datasetId,
                Value<String> scopeKey = const Value.absent(),
                required String payload,
                required String payloadSha256,
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => ReliefSnapshotCachesCompanion.insert(
                waterbodyId: waterbodyId,
                datasetId: datasetId,
                scopeKey: scopeKey,
                payload: payload,
                payloadSha256: payloadSha256,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReliefSnapshotCachesTable, ReliefSnapshotCache>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $ReliefSnapshotCachesTable,
                    ReliefSnapshotCache
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReliefSnapshotCachesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ReliefSnapshotCachesTable,
      ReliefSnapshotCache,
      $$ReliefSnapshotCachesTableFilterComposer,
      $$ReliefSnapshotCachesTableOrderingComposer,
      $$ReliefSnapshotCachesTableAnnotationComposer,
      $$ReliefSnapshotCachesTableCreateCompanionBuilder,
      $$ReliefSnapshotCachesTableUpdateCompanionBuilder,
      (
        ReliefSnapshotCache,
        BaseReferences<
          _$AppDatabase,
          $ReliefSnapshotCachesTable,
          ReliefSnapshotCache
        >,
      ),
      ReliefSnapshotCache,
      PrefetchHooks Function()
    >;
typedef $$RecommendationFeedbackTableCreateCompanionBuilder =
    RecommendationFeedbackCompanion Function({
      required String ownerId,
      required String id,
      Value<String?> response,
      Value<String?> pendingResponse,
      Value<int?> version,
      Value<bool> conflict,
      Value<int> rowid,
    });
typedef $$RecommendationFeedbackTableUpdateCompanionBuilder =
    RecommendationFeedbackCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String?> response,
      Value<String?> pendingResponse,
      Value<int?> version,
      Value<bool> conflict,
      Value<int> rowid,
    });

class $$RecommendationFeedbackTableFilterComposer
    extends Composer<_$AppDatabase, $RecommendationFeedbackTable> {
  $$RecommendationFeedbackTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get response => $composableBuilder(
    column: $table.response,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pendingResponse => $composableBuilder(
    column: $table.pendingResponse,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get conflict => $composableBuilder(
    column: $table.conflict,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecommendationFeedbackTableOrderingComposer
    extends Composer<_$AppDatabase, $RecommendationFeedbackTable> {
  $$RecommendationFeedbackTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get response => $composableBuilder(
    column: $table.response,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pendingResponse => $composableBuilder(
    column: $table.pendingResponse,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get conflict => $composableBuilder(
    column: $table.conflict,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecommendationFeedbackTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecommendationFeedbackTable> {
  $$RecommendationFeedbackTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get response =>
      $composableBuilder(column: $table.response, builder: (column) => column);

  GeneratedColumn<String> get pendingResponse => $composableBuilder(
    column: $table.pendingResponse,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<bool> get conflict =>
      $composableBuilder(column: $table.conflict, builder: (column) => column);
}

class $$RecommendationFeedbackTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecommendationFeedbackTable,
          RecommendationFeedbackRow,
          $$RecommendationFeedbackTableFilterComposer,
          $$RecommendationFeedbackTableOrderingComposer,
          $$RecommendationFeedbackTableAnnotationComposer,
          $$RecommendationFeedbackTableCreateCompanionBuilder,
          $$RecommendationFeedbackTableUpdateCompanionBuilder,
          (
            RecommendationFeedbackRow,
            BaseReferences<
              _$AppDatabase,
              $RecommendationFeedbackTable,
              RecommendationFeedbackRow
            >,
          ),
          RecommendationFeedbackRow,
          PrefetchHooks Function()
        > {
  $$RecommendationFeedbackTableTableManager(
    _$AppDatabase db,
    $RecommendationFeedbackTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecommendationFeedbackTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$RecommendationFeedbackTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$RecommendationFeedbackTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String?> response = const Value.absent(),
                Value<String?> pendingResponse = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<bool> conflict = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecommendationFeedbackCompanion(
                ownerId: ownerId,
                id: id,
                response: response,
                pendingResponse: pendingResponse,
                version: version,
                conflict: conflict,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                Value<String?> response = const Value.absent(),
                Value<String?> pendingResponse = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<bool> conflict = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecommendationFeedbackCompanion.insert(
                ownerId: ownerId,
                id: id,
                response: response,
                pendingResponse: pendingResponse,
                version: version,
                conflict: conflict,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $RecommendationFeedbackTable,
                    RecommendationFeedbackRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $RecommendationFeedbackTable,
                    RecommendationFeedbackRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecommendationFeedbackTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecommendationFeedbackTable,
      RecommendationFeedbackRow,
      $$RecommendationFeedbackTableFilterComposer,
      $$RecommendationFeedbackTableOrderingComposer,
      $$RecommendationFeedbackTableAnnotationComposer,
      $$RecommendationFeedbackTableCreateCompanionBuilder,
      $$RecommendationFeedbackTableUpdateCompanionBuilder,
      (
        RecommendationFeedbackRow,
        BaseReferences<
          _$AppDatabase,
          $RecommendationFeedbackTable,
          RecommendationFeedbackRow
        >,
      ),
      RecommendationFeedbackRow,
      PrefetchHooks Function()
    >;
typedef $$SyncStateTableCreateCompanionBuilder = SyncStateCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$SyncStateTableUpdateCompanionBuilder = SyncStateCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$SyncStateTableFilterComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncStateTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncStateTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$SyncStateTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncStateTable,
          SyncStateData,
          $$SyncStateTableFilterComposer,
          $$SyncStateTableOrderingComposer,
          $$SyncStateTableAnnotationComposer,
          $$SyncStateTableCreateCompanionBuilder,
          $$SyncStateTableUpdateCompanionBuilder,
          (
            SyncStateData,
            BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateData>,
          ),
          SyncStateData,
          PrefetchHooks Function()
        > {
  $$SyncStateTableTableManager(_$AppDatabase db, $SyncStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => SyncStateCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => SyncStateCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncStateTable, SyncStateData>(table),
                  BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncStateTable,
      SyncStateData,
      $$SyncStateTableFilterComposer,
      $$SyncStateTableOrderingComposer,
      $$SyncStateTableAnnotationComposer,
      $$SyncStateTableCreateCompanionBuilder,
      $$SyncStateTableUpdateCompanionBuilder,
      (
        SyncStateData,
        BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateData>,
      ),
      SyncStateData,
      PrefetchHooks Function()
    >;
typedef $$OutboxTableCreateCompanionBuilder = OutboxCompanion Function({
  Value<int> id,
  required String opId,
  required String entity,
  required String recordId,
  required String action,
  Value<int?> baseVersion,
  required String data,
  required OutboxStatus status,
  Value<int> attempts,
  Value<DateTime?> nextAttemptAt,
  Value<String?> lastError,
  required DateTime createdAt,
  required DateTime updatedAt,
});
typedef $$OutboxTableUpdateCompanionBuilder = OutboxCompanion Function({
  Value<int> id,
  Value<String> opId,
  Value<String> entity,
  Value<String> recordId,
  Value<String> action,
  Value<int?> baseVersion,
  Value<String> data,
  Value<OutboxStatus> status,
  Value<int> attempts,
  Value<DateTime?> nextAttemptAt,
  Value<String?> lastError,
  Value<DateTime> createdAt,
  Value<DateTime> updatedAt,
});

class $$OutboxTableFilterComposer
    extends Composer<_$AppDatabase, $OutboxTable> {
  $$OutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get opId => $composableBuilder(
    column: $table.opId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recordId => $composableBuilder(
    column: $table.recordId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get data => $composableBuilder(
    column: $table.data,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<OutboxStatus, OutboxStatus, String>
  get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxTableOrderingComposer
    extends Composer<_$AppDatabase, $OutboxTable> {
  $$OutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get opId => $composableBuilder(
    column: $table.opId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recordId => $composableBuilder(
    column: $table.recordId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get data => $composableBuilder(
    column: $table.data,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxTableAnnotationComposer
    extends Composer<_$AppDatabase, $OutboxTable> {
  $$OutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get opId =>
      $composableBuilder(column: $table.opId, builder: (column) => column);

  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get recordId =>
      $composableBuilder(column: $table.recordId, builder: (column) => column);

  GeneratedColumn<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => column);

  GeneratedColumn<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get data =>
      $composableBuilder(column: $table.data, builder: (column) => column);

  GeneratedColumnWithTypeConverter<OutboxStatus, String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<DateTime> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$OutboxTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OutboxTable,
          OutboxData,
          $$OutboxTableFilterComposer,
          $$OutboxTableOrderingComposer,
          $$OutboxTableAnnotationComposer,
          $$OutboxTableCreateCompanionBuilder,
          $$OutboxTableUpdateCompanionBuilder,
          (OutboxData, BaseReferences<_$AppDatabase, $OutboxTable, OutboxData>),
          OutboxData,
          PrefetchHooks Function()
        > {
  $$OutboxTableTableManager(_$AppDatabase db, $OutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> opId = const Value.absent(),
                Value<String> entity = const Value.absent(),
                Value<String> recordId = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                Value<String> data = const Value.absent(),
                Value<OutboxStatus> status = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<DateTime?> nextAttemptAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => OutboxCompanion(
                id: id,
                opId: opId,
                entity: entity,
                recordId: recordId,
                action: action,
                baseVersion: baseVersion,
                data: data,
                status: status,
                attempts: attempts,
                nextAttemptAt: nextAttemptAt,
                lastError: lastError,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String opId,
                required String entity,
                required String recordId,
                required String action,
                Value<int?> baseVersion = const Value.absent(),
                required String data,
                required OutboxStatus status,
                Value<int> attempts = const Value.absent(),
                Value<DateTime?> nextAttemptAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
              }) => OutboxCompanion.insert(
                id: id,
                opId: opId,
                entity: entity,
                recordId: recordId,
                action: action,
                baseVersion: baseVersion,
                data: data,
                status: status,
                attempts: attempts,
                nextAttemptAt: nextAttemptAt,
                lastError: lastError,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxTable, OutboxData>(table),
                  BaseReferences<_$AppDatabase, $OutboxTable, OutboxData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OutboxTable,
      OutboxData,
      $$OutboxTableFilterComposer,
      $$OutboxTableOrderingComposer,
      $$OutboxTableAnnotationComposer,
      $$OutboxTableCreateCompanionBuilder,
      $$OutboxTableUpdateCompanionBuilder,
      (OutboxData, BaseReferences<_$AppDatabase, $OutboxTable, OutboxData>),
      OutboxData,
      PrefetchHooks Function()
    >;
typedef $$ProfilesTableCreateCompanionBuilder = ProfilesCompanion Function({
  required String userId,
  required String publicId,
  Value<String?> nickname,
  Value<String?> countryCode,
  Value<String?> experience,
  Value<String?> fishingFrom,
  Value<String> fishingMethods,
  required int version,
  Value<int> rowid,
});
typedef $$ProfilesTableUpdateCompanionBuilder = ProfilesCompanion Function({
  Value<String> userId,
  Value<String> publicId,
  Value<String?> nickname,
  Value<String?> countryCode,
  Value<String?> experience,
  Value<String?> fishingFrom,
  Value<String> fishingMethods,
  Value<int> version,
  Value<int> rowid,
});

class $$ProfilesTableFilterComposer
    extends Composer<_$AppDatabase, $ProfilesTable> {
  $$ProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicId => $composableBuilder(
    column: $table.publicId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nickname => $composableBuilder(
    column: $table.nickname,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get countryCode => $composableBuilder(
    column: $table.countryCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get experience => $composableBuilder(
    column: $table.experience,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fishingFrom => $composableBuilder(
    column: $table.fishingFrom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fishingMethods => $composableBuilder(
    column: $table.fishingMethods,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProfilesTableOrderingComposer
    extends Composer<_$AppDatabase, $ProfilesTable> {
  $$ProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicId => $composableBuilder(
    column: $table.publicId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nickname => $composableBuilder(
    column: $table.nickname,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get countryCode => $composableBuilder(
    column: $table.countryCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get experience => $composableBuilder(
    column: $table.experience,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fishingFrom => $composableBuilder(
    column: $table.fishingFrom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fishingMethods => $composableBuilder(
    column: $table.fishingMethods,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProfilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProfilesTable> {
  $$ProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get publicId =>
      $composableBuilder(column: $table.publicId, builder: (column) => column);

  GeneratedColumn<String> get nickname =>
      $composableBuilder(column: $table.nickname, builder: (column) => column);

  GeneratedColumn<String> get countryCode => $composableBuilder(
    column: $table.countryCode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get experience => $composableBuilder(
    column: $table.experience,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fishingFrom => $composableBuilder(
    column: $table.fishingFrom,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fishingMethods => $composableBuilder(
    column: $table.fishingMethods,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$ProfilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProfilesTable,
          Profile,
          $$ProfilesTableFilterComposer,
          $$ProfilesTableOrderingComposer,
          $$ProfilesTableAnnotationComposer,
          $$ProfilesTableCreateCompanionBuilder,
          $$ProfilesTableUpdateCompanionBuilder,
          (Profile, BaseReferences<_$AppDatabase, $ProfilesTable, Profile>),
          Profile,
          PrefetchHooks Function()
        > {
  $$ProfilesTableTableManager(_$AppDatabase db, $ProfilesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProfilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> userId = const Value.absent(),
                Value<String> publicId = const Value.absent(),
                Value<String?> nickname = const Value.absent(),
                Value<String?> countryCode = const Value.absent(),
                Value<String?> experience = const Value.absent(),
                Value<String?> fishingFrom = const Value.absent(),
                Value<String> fishingMethods = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProfilesCompanion(
                userId: userId,
                publicId: publicId,
                nickname: nickname,
                countryCode: countryCode,
                experience: experience,
                fishingFrom: fishingFrom,
                fishingMethods: fishingMethods,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String userId,
                required String publicId,
                Value<String?> nickname = const Value.absent(),
                Value<String?> countryCode = const Value.absent(),
                Value<String?> experience = const Value.absent(),
                Value<String?> fishingFrom = const Value.absent(),
                Value<String> fishingMethods = const Value.absent(),
                required int version,
                Value<int> rowid = const Value.absent(),
              }) => ProfilesCompanion.insert(
                userId: userId,
                publicId: publicId,
                nickname: nickname,
                countryCode: countryCode,
                experience: experience,
                fishingFrom: fishingFrom,
                fishingMethods: fishingMethods,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProfilesTable, Profile>(table),
                  BaseReferences<_$AppDatabase, $ProfilesTable, Profile>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProfilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProfilesTable,
      Profile,
      $$ProfilesTableFilterComposer,
      $$ProfilesTableOrderingComposer,
      $$ProfilesTableAnnotationComposer,
      $$ProfilesTableCreateCompanionBuilder,
      $$ProfilesTableUpdateCompanionBuilder,
      (Profile, BaseReferences<_$AppDatabase, $ProfilesTable, Profile>),
      Profile,
      PrefetchHooks Function()
    >;
typedef $$PreferencesTableCreateCompanionBuilder =
    PreferencesCompanion Function({
      required String userId,
      required String lengthUnit,
      required String distanceUnit,
      required String weightUnit,
      required String temperatureUnit,
      required String speedUnit,
      required String pressureUnit,
      required int version,
      Value<int> rowid,
    });
typedef $$PreferencesTableUpdateCompanionBuilder =
    PreferencesCompanion Function({
      Value<String> userId,
      Value<String> lengthUnit,
      Value<String> distanceUnit,
      Value<String> weightUnit,
      Value<String> temperatureUnit,
      Value<String> speedUnit,
      Value<String> pressureUnit,
      Value<int> version,
      Value<int> rowid,
    });

class $$PreferencesTableFilterComposer
    extends Composer<_$AppDatabase, $PreferencesTable> {
  $$PreferencesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lengthUnit => $composableBuilder(
    column: $table.lengthUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get distanceUnit => $composableBuilder(
    column: $table.distanceUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get weightUnit => $composableBuilder(
    column: $table.weightUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get temperatureUnit => $composableBuilder(
    column: $table.temperatureUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get speedUnit => $composableBuilder(
    column: $table.speedUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pressureUnit => $composableBuilder(
    column: $table.pressureUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PreferencesTableOrderingComposer
    extends Composer<_$AppDatabase, $PreferencesTable> {
  $$PreferencesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lengthUnit => $composableBuilder(
    column: $table.lengthUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get distanceUnit => $composableBuilder(
    column: $table.distanceUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get weightUnit => $composableBuilder(
    column: $table.weightUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get temperatureUnit => $composableBuilder(
    column: $table.temperatureUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get speedUnit => $composableBuilder(
    column: $table.speedUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pressureUnit => $composableBuilder(
    column: $table.pressureUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PreferencesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PreferencesTable> {
  $$PreferencesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get lengthUnit => $composableBuilder(
    column: $table.lengthUnit,
    builder: (column) => column,
  );

  GeneratedColumn<String> get distanceUnit => $composableBuilder(
    column: $table.distanceUnit,
    builder: (column) => column,
  );

  GeneratedColumn<String> get weightUnit => $composableBuilder(
    column: $table.weightUnit,
    builder: (column) => column,
  );

  GeneratedColumn<String> get temperatureUnit => $composableBuilder(
    column: $table.temperatureUnit,
    builder: (column) => column,
  );

  GeneratedColumn<String> get speedUnit =>
      $composableBuilder(column: $table.speedUnit, builder: (column) => column);

  GeneratedColumn<String> get pressureUnit => $composableBuilder(
    column: $table.pressureUnit,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$PreferencesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PreferencesTable,
          Preference,
          $$PreferencesTableFilterComposer,
          $$PreferencesTableOrderingComposer,
          $$PreferencesTableAnnotationComposer,
          $$PreferencesTableCreateCompanionBuilder,
          $$PreferencesTableUpdateCompanionBuilder,
          (
            Preference,
            BaseReferences<_$AppDatabase, $PreferencesTable, Preference>,
          ),
          Preference,
          PrefetchHooks Function()
        > {
  $$PreferencesTableTableManager(_$AppDatabase db, $PreferencesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PreferencesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PreferencesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PreferencesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> userId = const Value.absent(),
                Value<String> lengthUnit = const Value.absent(),
                Value<String> distanceUnit = const Value.absent(),
                Value<String> weightUnit = const Value.absent(),
                Value<String> temperatureUnit = const Value.absent(),
                Value<String> speedUnit = const Value.absent(),
                Value<String> pressureUnit = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PreferencesCompanion(
                userId: userId,
                lengthUnit: lengthUnit,
                distanceUnit: distanceUnit,
                weightUnit: weightUnit,
                temperatureUnit: temperatureUnit,
                speedUnit: speedUnit,
                pressureUnit: pressureUnit,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String userId,
                required String lengthUnit,
                required String distanceUnit,
                required String weightUnit,
                required String temperatureUnit,
                required String speedUnit,
                required String pressureUnit,
                required int version,
                Value<int> rowid = const Value.absent(),
              }) => PreferencesCompanion.insert(
                userId: userId,
                lengthUnit: lengthUnit,
                distanceUnit: distanceUnit,
                weightUnit: weightUnit,
                temperatureUnit: temperatureUnit,
                speedUnit: speedUnit,
                pressureUnit: pressureUnit,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PreferencesTable, Preference>(table),
                  BaseReferences<_$AppDatabase, $PreferencesTable, Preference>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PreferencesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PreferencesTable,
      Preference,
      $$PreferencesTableFilterComposer,
      $$PreferencesTableOrderingComposer,
      $$PreferencesTableAnnotationComposer,
      $$PreferencesTableCreateCompanionBuilder,
      $$PreferencesTableUpdateCompanionBuilder,
      (
        Preference,
        BaseReferences<_$AppDatabase, $PreferencesTable, Preference>,
      ),
      Preference,
      PrefetchHooks Function()
    >;
typedef $$WeatherSnapshotsTableCreateCompanionBuilder =
    WeatherSnapshotsCompanion Function({
      required String kind,
      required double latitude,
      required double longitude,
      required String payload,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$WeatherSnapshotsTableUpdateCompanionBuilder =
    WeatherSnapshotsCompanion Function({
      Value<String> kind,
      Value<double> latitude,
      Value<double> longitude,
      Value<String> payload,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$WeatherSnapshotsTableFilterComposer
    extends Composer<_$AppDatabase, $WeatherSnapshotsTable> {
  $$WeatherSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WeatherSnapshotsTableOrderingComposer
    extends Composer<_$AppDatabase, $WeatherSnapshotsTable> {
  $$WeatherSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WeatherSnapshotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WeatherSnapshotsTable> {
  $$WeatherSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<double> get latitude =>
      $composableBuilder(column: $table.latitude, builder: (column) => column);

  GeneratedColumn<double> get longitude =>
      $composableBuilder(column: $table.longitude, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$WeatherSnapshotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WeatherSnapshotsTable,
          WeatherSnapshot,
          $$WeatherSnapshotsTableFilterComposer,
          $$WeatherSnapshotsTableOrderingComposer,
          $$WeatherSnapshotsTableAnnotationComposer,
          $$WeatherSnapshotsTableCreateCompanionBuilder,
          $$WeatherSnapshotsTableUpdateCompanionBuilder,
          (
            WeatherSnapshot,
            BaseReferences<
              _$AppDatabase,
              $WeatherSnapshotsTable,
              WeatherSnapshot
            >,
          ),
          WeatherSnapshot,
          PrefetchHooks Function()
        > {
  $$WeatherSnapshotsTableTableManager(
    _$AppDatabase db,
    $WeatherSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WeatherSnapshotsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WeatherSnapshotsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WeatherSnapshotsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> kind = const Value.absent(),
                Value<double> latitude = const Value.absent(),
                Value<double> longitude = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WeatherSnapshotsCompanion(
                kind: kind,
                latitude: latitude,
                longitude: longitude,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String kind,
                required double latitude,
                required double longitude,
                required String payload,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => WeatherSnapshotsCompanion.insert(
                kind: kind,
                latitude: latitude,
                longitude: longitude,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WeatherSnapshotsTable, WeatherSnapshot>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WeatherSnapshotsTable,
                    WeatherSnapshot
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WeatherSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WeatherSnapshotsTable,
      WeatherSnapshot,
      $$WeatherSnapshotsTableFilterComposer,
      $$WeatherSnapshotsTableOrderingComposer,
      $$WeatherSnapshotsTableAnnotationComposer,
      $$WeatherSnapshotsTableCreateCompanionBuilder,
      $$WeatherSnapshotsTableUpdateCompanionBuilder,
      (
        WeatherSnapshot,
        BaseReferences<_$AppDatabase, $WeatherSnapshotsTable, WeatherSnapshot>,
      ),
      WeatherSnapshot,
      PrefetchHooks Function()
    >;
typedef $$WaterbodyCardsTableCreateCompanionBuilder =
    WaterbodyCardsCompanion Function({
      required String id,
      Value<String?> name,
      required String outline,
      required double minLatitude,
      required double minLongitude,
      required double maxLatitude,
      required double maxLongitude,
      required String depths,
      Value<String?> details,
      Value<String?> weather,
      Value<DateTime?> weatherFetchedAt,
      required DateTime fetchedAt,
      required DateTime viewedAt,
      Value<int> rowid,
    });
typedef $$WaterbodyCardsTableUpdateCompanionBuilder =
    WaterbodyCardsCompanion Function({
      Value<String> id,
      Value<String?> name,
      Value<String> outline,
      Value<double> minLatitude,
      Value<double> minLongitude,
      Value<double> maxLatitude,
      Value<double> maxLongitude,
      Value<String> depths,
      Value<String?> details,
      Value<String?> weather,
      Value<DateTime?> weatherFetchedAt,
      Value<DateTime> fetchedAt,
      Value<DateTime> viewedAt,
      Value<int> rowid,
    });

class $$WaterbodyCardsTableFilterComposer
    extends Composer<_$AppDatabase, $WaterbodyCardsTable> {
  $$WaterbodyCardsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get outline => $composableBuilder(
    column: $table.outline,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get minLatitude => $composableBuilder(
    column: $table.minLatitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get minLongitude => $composableBuilder(
    column: $table.minLongitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get maxLatitude => $composableBuilder(
    column: $table.maxLatitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get maxLongitude => $composableBuilder(
    column: $table.maxLongitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get depths => $composableBuilder(
    column: $table.depths,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get details => $composableBuilder(
    column: $table.details,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get weather => $composableBuilder(
    column: $table.weather,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get weatherFetchedAt => $composableBuilder(
    column: $table.weatherFetchedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get viewedAt => $composableBuilder(
    column: $table.viewedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WaterbodyCardsTableOrderingComposer
    extends Composer<_$AppDatabase, $WaterbodyCardsTable> {
  $$WaterbodyCardsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get outline => $composableBuilder(
    column: $table.outline,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get minLatitude => $composableBuilder(
    column: $table.minLatitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get minLongitude => $composableBuilder(
    column: $table.minLongitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get maxLatitude => $composableBuilder(
    column: $table.maxLatitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get maxLongitude => $composableBuilder(
    column: $table.maxLongitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get depths => $composableBuilder(
    column: $table.depths,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get details => $composableBuilder(
    column: $table.details,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get weather => $composableBuilder(
    column: $table.weather,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get weatherFetchedAt => $composableBuilder(
    column: $table.weatherFetchedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get viewedAt => $composableBuilder(
    column: $table.viewedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WaterbodyCardsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WaterbodyCardsTable> {
  $$WaterbodyCardsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get outline =>
      $composableBuilder(column: $table.outline, builder: (column) => column);

  GeneratedColumn<double> get minLatitude => $composableBuilder(
    column: $table.minLatitude,
    builder: (column) => column,
  );

  GeneratedColumn<double> get minLongitude => $composableBuilder(
    column: $table.minLongitude,
    builder: (column) => column,
  );

  GeneratedColumn<double> get maxLatitude => $composableBuilder(
    column: $table.maxLatitude,
    builder: (column) => column,
  );

  GeneratedColumn<double> get maxLongitude => $composableBuilder(
    column: $table.maxLongitude,
    builder: (column) => column,
  );

  GeneratedColumn<String> get depths =>
      $composableBuilder(column: $table.depths, builder: (column) => column);

  GeneratedColumn<String> get details =>
      $composableBuilder(column: $table.details, builder: (column) => column);

  GeneratedColumn<String> get weather =>
      $composableBuilder(column: $table.weather, builder: (column) => column);

  GeneratedColumn<DateTime> get weatherFetchedAt => $composableBuilder(
    column: $table.weatherFetchedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get viewedAt =>
      $composableBuilder(column: $table.viewedAt, builder: (column) => column);
}

class $$WaterbodyCardsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WaterbodyCardsTable,
          WaterbodyCardRow,
          $$WaterbodyCardsTableFilterComposer,
          $$WaterbodyCardsTableOrderingComposer,
          $$WaterbodyCardsTableAnnotationComposer,
          $$WaterbodyCardsTableCreateCompanionBuilder,
          $$WaterbodyCardsTableUpdateCompanionBuilder,
          (
            WaterbodyCardRow,
            BaseReferences<
              _$AppDatabase,
              $WaterbodyCardsTable,
              WaterbodyCardRow
            >,
          ),
          WaterbodyCardRow,
          PrefetchHooks Function()
        > {
  $$WaterbodyCardsTableTableManager(
    _$AppDatabase db,
    $WaterbodyCardsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WaterbodyCardsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WaterbodyCardsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WaterbodyCardsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<String> outline = const Value.absent(),
                Value<double> minLatitude = const Value.absent(),
                Value<double> minLongitude = const Value.absent(),
                Value<double> maxLatitude = const Value.absent(),
                Value<double> maxLongitude = const Value.absent(),
                Value<String> depths = const Value.absent(),
                Value<String?> details = const Value.absent(),
                Value<String?> weather = const Value.absent(),
                Value<DateTime?> weatherFetchedAt = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<DateTime> viewedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WaterbodyCardsCompanion(
                id: id,
                name: name,
                outline: outline,
                minLatitude: minLatitude,
                minLongitude: minLongitude,
                maxLatitude: maxLatitude,
                maxLongitude: maxLongitude,
                depths: depths,
                details: details,
                weather: weather,
                weatherFetchedAt: weatherFetchedAt,
                fetchedAt: fetchedAt,
                viewedAt: viewedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> name = const Value.absent(),
                required String outline,
                required double minLatitude,
                required double minLongitude,
                required double maxLatitude,
                required double maxLongitude,
                required String depths,
                Value<String?> details = const Value.absent(),
                Value<String?> weather = const Value.absent(),
                Value<DateTime?> weatherFetchedAt = const Value.absent(),
                required DateTime fetchedAt,
                required DateTime viewedAt,
                Value<int> rowid = const Value.absent(),
              }) => WaterbodyCardsCompanion.insert(
                id: id,
                name: name,
                outline: outline,
                minLatitude: minLatitude,
                minLongitude: minLongitude,
                maxLatitude: maxLatitude,
                maxLongitude: maxLongitude,
                depths: depths,
                details: details,
                weather: weather,
                weatherFetchedAt: weatherFetchedAt,
                fetchedAt: fetchedAt,
                viewedAt: viewedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WaterbodyCardsTable, WaterbodyCardRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WaterbodyCardsTable,
                    WaterbodyCardRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WaterbodyCardsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WaterbodyCardsTable,
      WaterbodyCardRow,
      $$WaterbodyCardsTableFilterComposer,
      $$WaterbodyCardsTableOrderingComposer,
      $$WaterbodyCardsTableAnnotationComposer,
      $$WaterbodyCardsTableCreateCompanionBuilder,
      $$WaterbodyCardsTableUpdateCompanionBuilder,
      (
        WaterbodyCardRow,
        BaseReferences<_$AppDatabase, $WaterbodyCardsTable, WaterbodyCardRow>,
      ),
      WaterbodyCardRow,
      PrefetchHooks Function()
    >;
typedef $$FavoriteWaterbodiesTableCreateCompanionBuilder =
    FavoriteWaterbodiesCompanion Function({
      required String userId,
      required String waterbodyId,
      Value<String?> name,
      Value<double?> latitude,
      Value<double?> longitude,
      required DateTime addedAt,
      Value<int> version,
      Value<int> rowid,
    });
typedef $$FavoriteWaterbodiesTableUpdateCompanionBuilder =
    FavoriteWaterbodiesCompanion Function({
      Value<String> userId,
      Value<String> waterbodyId,
      Value<String?> name,
      Value<double?> latitude,
      Value<double?> longitude,
      Value<DateTime> addedAt,
      Value<int> version,
      Value<int> rowid,
    });

class $$FavoriteWaterbodiesTableFilterComposer
    extends Composer<_$AppDatabase, $FavoriteWaterbodiesTable> {
  $$FavoriteWaterbodiesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FavoriteWaterbodiesTableOrderingComposer
    extends Composer<_$AppDatabase, $FavoriteWaterbodiesTable> {
  $$FavoriteWaterbodiesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FavoriteWaterbodiesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FavoriteWaterbodiesTable> {
  $$FavoriteWaterbodiesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<double> get latitude =>
      $composableBuilder(column: $table.latitude, builder: (column) => column);

  GeneratedColumn<double> get longitude =>
      $composableBuilder(column: $table.longitude, builder: (column) => column);

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$FavoriteWaterbodiesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FavoriteWaterbodiesTable,
          FavoriteWaterbodyRow,
          $$FavoriteWaterbodiesTableFilterComposer,
          $$FavoriteWaterbodiesTableOrderingComposer,
          $$FavoriteWaterbodiesTableAnnotationComposer,
          $$FavoriteWaterbodiesTableCreateCompanionBuilder,
          $$FavoriteWaterbodiesTableUpdateCompanionBuilder,
          (
            FavoriteWaterbodyRow,
            BaseReferences<
              _$AppDatabase,
              $FavoriteWaterbodiesTable,
              FavoriteWaterbodyRow
            >,
          ),
          FavoriteWaterbodyRow,
          PrefetchHooks Function()
        > {
  $$FavoriteWaterbodiesTableTableManager(
    _$AppDatabase db,
    $FavoriteWaterbodiesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FavoriteWaterbodiesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FavoriteWaterbodiesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$FavoriteWaterbodiesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> userId = const Value.absent(),
                Value<String> waterbodyId = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<double?> latitude = const Value.absent(),
                Value<double?> longitude = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavoriteWaterbodiesCompanion(
                userId: userId,
                waterbodyId: waterbodyId,
                name: name,
                latitude: latitude,
                longitude: longitude,
                addedAt: addedAt,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String userId,
                required String waterbodyId,
                Value<String?> name = const Value.absent(),
                Value<double?> latitude = const Value.absent(),
                Value<double?> longitude = const Value.absent(),
                required DateTime addedAt,
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavoriteWaterbodiesCompanion.insert(
                userId: userId,
                waterbodyId: waterbodyId,
                name: name,
                latitude: latitude,
                longitude: longitude,
                addedAt: addedAt,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FavoriteWaterbodiesTable, FavoriteWaterbodyRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FavoriteWaterbodiesTable,
                    FavoriteWaterbodyRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FavoriteWaterbodiesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FavoriteWaterbodiesTable,
      FavoriteWaterbodyRow,
      $$FavoriteWaterbodiesTableFilterComposer,
      $$FavoriteWaterbodiesTableOrderingComposer,
      $$FavoriteWaterbodiesTableAnnotationComposer,
      $$FavoriteWaterbodiesTableCreateCompanionBuilder,
      $$FavoriteWaterbodiesTableUpdateCompanionBuilder,
      (
        FavoriteWaterbodyRow,
        BaseReferences<
          _$AppDatabase,
          $FavoriteWaterbodiesTable,
          FavoriteWaterbodyRow
        >,
      ),
      FavoriteWaterbodyRow,
      PrefetchHooks Function()
    >;
typedef $$CachedImagesTableCreateCompanionBuilder =
    CachedImagesCompanion Function({
      required String url,
      required Uint8List bytes,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$CachedImagesTableUpdateCompanionBuilder =
    CachedImagesCompanion Function({
      Value<String> url,
      Value<Uint8List> bytes,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$CachedImagesTableFilterComposer
    extends Composer<_$AppDatabase, $CachedImagesTable> {
  $$CachedImagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get url => $composableBuilder(
    column: $table.url,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get bytes => $composableBuilder(
    column: $table.bytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CachedImagesTableOrderingComposer
    extends Composer<_$AppDatabase, $CachedImagesTable> {
  $$CachedImagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get url => $composableBuilder(
    column: $table.url,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get bytes => $composableBuilder(
    column: $table.bytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CachedImagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CachedImagesTable> {
  $$CachedImagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get url =>
      $composableBuilder(column: $table.url, builder: (column) => column);

  GeneratedColumn<Uint8List> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$CachedImagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CachedImagesTable,
          CachedImage,
          $$CachedImagesTableFilterComposer,
          $$CachedImagesTableOrderingComposer,
          $$CachedImagesTableAnnotationComposer,
          $$CachedImagesTableCreateCompanionBuilder,
          $$CachedImagesTableUpdateCompanionBuilder,
          (
            CachedImage,
            BaseReferences<_$AppDatabase, $CachedImagesTable, CachedImage>,
          ),
          CachedImage,
          PrefetchHooks Function()
        > {
  $$CachedImagesTableTableManager(_$AppDatabase db, $CachedImagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CachedImagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CachedImagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CachedImagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> url = const Value.absent(),
                Value<Uint8List> bytes = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CachedImagesCompanion(
                url: url,
                bytes: bytes,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String url,
                required Uint8List bytes,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => CachedImagesCompanion.insert(
                url: url,
                bytes: bytes,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CachedImagesTable, CachedImage>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $CachedImagesTable,
                    CachedImage
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CachedImagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CachedImagesTable,
      CachedImage,
      $$CachedImagesTableFilterComposer,
      $$CachedImagesTableOrderingComposer,
      $$CachedImagesTableAnnotationComposer,
      $$CachedImagesTableCreateCompanionBuilder,
      $$CachedImagesTableUpdateCompanionBuilder,
      (
        CachedImage,
        BaseReferences<_$AppDatabase, $CachedImagesTable, CachedImage>,
      ),
      CachedImage,
      PrefetchHooks Function()
    >;
typedef $$ActivityChecksTableCreateCompanionBuilder =
    ActivityChecksCompanion Function({
      required String id,
      required String ownerId,
      required String waterbodyId,
      required String species,
      required String modelVersion,
      required String inputs,
      required String prediction,
      required DateTime createdAt,
      Value<int?> observedCount,
      Value<double?> durationSeconds,
      Value<DateTime?> reportedAt,
      Value<int> rowid,
    });
typedef $$ActivityChecksTableUpdateCompanionBuilder =
    ActivityChecksCompanion Function({
      Value<String> id,
      Value<String> ownerId,
      Value<String> waterbodyId,
      Value<String> species,
      Value<String> modelVersion,
      Value<String> inputs,
      Value<String> prediction,
      Value<DateTime> createdAt,
      Value<int?> observedCount,
      Value<double?> durationSeconds,
      Value<DateTime?> reportedAt,
      Value<int> rowid,
    });

class $$ActivityChecksTableFilterComposer
    extends Composer<_$AppDatabase, $ActivityChecksTable> {
  $$ActivityChecksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get species => $composableBuilder(
    column: $table.species,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get inputs => $composableBuilder(
    column: $table.inputs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get prediction => $composableBuilder(
    column: $table.prediction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get observedCount => $composableBuilder(
    column: $table.observedCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get durationSeconds => $composableBuilder(
    column: $table.durationSeconds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get reportedAt => $composableBuilder(
    column: $table.reportedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ActivityChecksTableOrderingComposer
    extends Composer<_$AppDatabase, $ActivityChecksTable> {
  $$ActivityChecksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get species => $composableBuilder(
    column: $table.species,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get inputs => $composableBuilder(
    column: $table.inputs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get prediction => $composableBuilder(
    column: $table.prediction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get observedCount => $composableBuilder(
    column: $table.observedCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get durationSeconds => $composableBuilder(
    column: $table.durationSeconds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get reportedAt => $composableBuilder(
    column: $table.reportedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ActivityChecksTableAnnotationComposer
    extends Composer<_$AppDatabase, $ActivityChecksTable> {
  $$ActivityChecksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get species =>
      $composableBuilder(column: $table.species, builder: (column) => column);

  GeneratedColumn<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get inputs =>
      $composableBuilder(column: $table.inputs, builder: (column) => column);

  GeneratedColumn<String> get prediction => $composableBuilder(
    column: $table.prediction,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get observedCount => $composableBuilder(
    column: $table.observedCount,
    builder: (column) => column,
  );

  GeneratedColumn<double> get durationSeconds => $composableBuilder(
    column: $table.durationSeconds,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get reportedAt => $composableBuilder(
    column: $table.reportedAt,
    builder: (column) => column,
  );
}

class $$ActivityChecksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ActivityChecksTable,
          ActivityCheck,
          $$ActivityChecksTableFilterComposer,
          $$ActivityChecksTableOrderingComposer,
          $$ActivityChecksTableAnnotationComposer,
          $$ActivityChecksTableCreateCompanionBuilder,
          $$ActivityChecksTableUpdateCompanionBuilder,
          (
            ActivityCheck,
            BaseReferences<_$AppDatabase, $ActivityChecksTable, ActivityCheck>,
          ),
          ActivityCheck,
          PrefetchHooks Function()
        > {
  $$ActivityChecksTableTableManager(
    _$AppDatabase db,
    $ActivityChecksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ActivityChecksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ActivityChecksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ActivityChecksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerId = const Value.absent(),
                Value<String> waterbodyId = const Value.absent(),
                Value<String> species = const Value.absent(),
                Value<String> modelVersion = const Value.absent(),
                Value<String> inputs = const Value.absent(),
                Value<String> prediction = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int?> observedCount = const Value.absent(),
                Value<double?> durationSeconds = const Value.absent(),
                Value<DateTime?> reportedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ActivityChecksCompanion(
                id: id,
                ownerId: ownerId,
                waterbodyId: waterbodyId,
                species: species,
                modelVersion: modelVersion,
                inputs: inputs,
                prediction: prediction,
                createdAt: createdAt,
                observedCount: observedCount,
                durationSeconds: durationSeconds,
                reportedAt: reportedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerId,
                required String waterbodyId,
                required String species,
                required String modelVersion,
                required String inputs,
                required String prediction,
                required DateTime createdAt,
                Value<int?> observedCount = const Value.absent(),
                Value<double?> durationSeconds = const Value.absent(),
                Value<DateTime?> reportedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ActivityChecksCompanion.insert(
                id: id,
                ownerId: ownerId,
                waterbodyId: waterbodyId,
                species: species,
                modelVersion: modelVersion,
                inputs: inputs,
                prediction: prediction,
                createdAt: createdAt,
                observedCount: observedCount,
                durationSeconds: durationSeconds,
                reportedAt: reportedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ActivityChecksTable, ActivityCheck>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ActivityChecksTable,
                    ActivityCheck
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ActivityChecksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ActivityChecksTable,
      ActivityCheck,
      $$ActivityChecksTableFilterComposer,
      $$ActivityChecksTableOrderingComposer,
      $$ActivityChecksTableAnnotationComposer,
      $$ActivityChecksTableCreateCompanionBuilder,
      $$ActivityChecksTableUpdateCompanionBuilder,
      (
        ActivityCheck,
        BaseReferences<_$AppDatabase, $ActivityChecksTable, ActivityCheck>,
      ),
      ActivityCheck,
      PrefetchHooks Function()
    >;
typedef $$WaterbodyFishSnapshotsTableCreateCompanionBuilder =
    WaterbodyFishSnapshotsCompanion Function({
      required String waterbodyId,
      required String payload,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$WaterbodyFishSnapshotsTableUpdateCompanionBuilder =
    WaterbodyFishSnapshotsCompanion Function({
      Value<String> waterbodyId,
      Value<String> payload,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$WaterbodyFishSnapshotsTableFilterComposer
    extends Composer<_$AppDatabase, $WaterbodyFishSnapshotsTable> {
  $$WaterbodyFishSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WaterbodyFishSnapshotsTableOrderingComposer
    extends Composer<_$AppDatabase, $WaterbodyFishSnapshotsTable> {
  $$WaterbodyFishSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WaterbodyFishSnapshotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WaterbodyFishSnapshotsTable> {
  $$WaterbodyFishSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$WaterbodyFishSnapshotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WaterbodyFishSnapshotsTable,
          WaterbodyFishSnapshot,
          $$WaterbodyFishSnapshotsTableFilterComposer,
          $$WaterbodyFishSnapshotsTableOrderingComposer,
          $$WaterbodyFishSnapshotsTableAnnotationComposer,
          $$WaterbodyFishSnapshotsTableCreateCompanionBuilder,
          $$WaterbodyFishSnapshotsTableUpdateCompanionBuilder,
          (
            WaterbodyFishSnapshot,
            BaseReferences<
              _$AppDatabase,
              $WaterbodyFishSnapshotsTable,
              WaterbodyFishSnapshot
            >,
          ),
          WaterbodyFishSnapshot,
          PrefetchHooks Function()
        > {
  $$WaterbodyFishSnapshotsTableTableManager(
    _$AppDatabase db,
    $WaterbodyFishSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WaterbodyFishSnapshotsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$WaterbodyFishSnapshotsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$WaterbodyFishSnapshotsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> waterbodyId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WaterbodyFishSnapshotsCompanion(
                waterbodyId: waterbodyId,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String waterbodyId,
                required String payload,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => WaterbodyFishSnapshotsCompanion.insert(
                waterbodyId: waterbodyId,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $WaterbodyFishSnapshotsTable,
                    WaterbodyFishSnapshot
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WaterbodyFishSnapshotsTable,
                    WaterbodyFishSnapshot
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WaterbodyFishSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WaterbodyFishSnapshotsTable,
      WaterbodyFishSnapshot,
      $$WaterbodyFishSnapshotsTableFilterComposer,
      $$WaterbodyFishSnapshotsTableOrderingComposer,
      $$WaterbodyFishSnapshotsTableAnnotationComposer,
      $$WaterbodyFishSnapshotsTableCreateCompanionBuilder,
      $$WaterbodyFishSnapshotsTableUpdateCompanionBuilder,
      (
        WaterbodyFishSnapshot,
        BaseReferences<
          _$AppDatabase,
          $WaterbodyFishSnapshotsTable,
          WaterbodyFishSnapshot
        >,
      ),
      WaterbodyFishSnapshot,
      PrefetchHooks Function()
    >;
typedef $$RecommendationSnapshotsTableCreateCompanionBuilder =
    RecommendationSnapshotsCompanion Function({
      required String userId,
      required String scopeKey,
      Value<String?> payload,
      Value<bool> isCurrent,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$RecommendationSnapshotsTableUpdateCompanionBuilder =
    RecommendationSnapshotsCompanion Function({
      Value<String> userId,
      Value<String> scopeKey,
      Value<String?> payload,
      Value<bool> isCurrent,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$RecommendationSnapshotsTableFilterComposer
    extends Composer<_$AppDatabase, $RecommendationSnapshotsTable> {
  $$RecommendationSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scopeKey => $composableBuilder(
    column: $table.scopeKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isCurrent => $composableBuilder(
    column: $table.isCurrent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecommendationSnapshotsTableOrderingComposer
    extends Composer<_$AppDatabase, $RecommendationSnapshotsTable> {
  $$RecommendationSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scopeKey => $composableBuilder(
    column: $table.scopeKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isCurrent => $composableBuilder(
    column: $table.isCurrent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecommendationSnapshotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecommendationSnapshotsTable> {
  $$RecommendationSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get scopeKey =>
      $composableBuilder(column: $table.scopeKey, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<bool> get isCurrent =>
      $composableBuilder(column: $table.isCurrent, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$RecommendationSnapshotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecommendationSnapshotsTable,
          RecommendationSnapshotRow,
          $$RecommendationSnapshotsTableFilterComposer,
          $$RecommendationSnapshotsTableOrderingComposer,
          $$RecommendationSnapshotsTableAnnotationComposer,
          $$RecommendationSnapshotsTableCreateCompanionBuilder,
          $$RecommendationSnapshotsTableUpdateCompanionBuilder,
          (
            RecommendationSnapshotRow,
            BaseReferences<
              _$AppDatabase,
              $RecommendationSnapshotsTable,
              RecommendationSnapshotRow
            >,
          ),
          RecommendationSnapshotRow,
          PrefetchHooks Function()
        > {
  $$RecommendationSnapshotsTableTableManager(
    _$AppDatabase db,
    $RecommendationSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecommendationSnapshotsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$RecommendationSnapshotsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$RecommendationSnapshotsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> userId = const Value.absent(),
                Value<String> scopeKey = const Value.absent(),
                Value<String?> payload = const Value.absent(),
                Value<bool> isCurrent = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecommendationSnapshotsCompanion(
                userId: userId,
                scopeKey: scopeKey,
                payload: payload,
                isCurrent: isCurrent,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String userId,
                required String scopeKey,
                Value<String?> payload = const Value.absent(),
                Value<bool> isCurrent = const Value.absent(),
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => RecommendationSnapshotsCompanion.insert(
                userId: userId,
                scopeKey: scopeKey,
                payload: payload,
                isCurrent: isCurrent,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $RecommendationSnapshotsTable,
                    RecommendationSnapshotRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $RecommendationSnapshotsTable,
                    RecommendationSnapshotRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecommendationSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecommendationSnapshotsTable,
      RecommendationSnapshotRow,
      $$RecommendationSnapshotsTableFilterComposer,
      $$RecommendationSnapshotsTableOrderingComposer,
      $$RecommendationSnapshotsTableAnnotationComposer,
      $$RecommendationSnapshotsTableCreateCompanionBuilder,
      $$RecommendationSnapshotsTableUpdateCompanionBuilder,
      (
        RecommendationSnapshotRow,
        BaseReferences<
          _$AppDatabase,
          $RecommendationSnapshotsTable,
          RecommendationSnapshotRow
        >,
      ),
      RecommendationSnapshotRow,
      PrefetchHooks Function()
    >;
typedef $$RecommendationRequestsTableCreateCompanionBuilder =
    RecommendationRequestsCompanion Function({
      required String userId,
      required String scopeKey,
      required String requestKey,
      Value<String?> operationId,
      required RecommendationRequestPhase phase,
      Value<String?> errorCode,
      Value<int?> quotaUnits,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$RecommendationRequestsTableUpdateCompanionBuilder =
    RecommendationRequestsCompanion Function({
      Value<String> userId,
      Value<String> scopeKey,
      Value<String> requestKey,
      Value<String?> operationId,
      Value<RecommendationRequestPhase> phase,
      Value<String?> errorCode,
      Value<int?> quotaUnits,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$RecommendationRequestsTableFilterComposer
    extends Composer<_$AppDatabase, $RecommendationRequestsTable> {
  $$RecommendationRequestsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scopeKey => $composableBuilder(
    column: $table.scopeKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get requestKey => $composableBuilder(
    column: $table.requestKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<
    RecommendationRequestPhase,
    RecommendationRequestPhase,
    String
  >
  get phase => $composableBuilder(
    column: $table.phase,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get quotaUnits => $composableBuilder(
    column: $table.quotaUnits,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecommendationRequestsTableOrderingComposer
    extends Composer<_$AppDatabase, $RecommendationRequestsTable> {
  $$RecommendationRequestsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scopeKey => $composableBuilder(
    column: $table.scopeKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get requestKey => $composableBuilder(
    column: $table.requestKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phase => $composableBuilder(
    column: $table.phase,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get quotaUnits => $composableBuilder(
    column: $table.quotaUnits,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecommendationRequestsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecommendationRequestsTable> {
  $$RecommendationRequestsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get scopeKey =>
      $composableBuilder(column: $table.scopeKey, builder: (column) => column);

  GeneratedColumn<String> get requestKey => $composableBuilder(
    column: $table.requestKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<RecommendationRequestPhase, String>
  get phase =>
      $composableBuilder(column: $table.phase, builder: (column) => column);

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<int> get quotaUnits => $composableBuilder(
    column: $table.quotaUnits,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$RecommendationRequestsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecommendationRequestsTable,
          RecommendationRequestRow,
          $$RecommendationRequestsTableFilterComposer,
          $$RecommendationRequestsTableOrderingComposer,
          $$RecommendationRequestsTableAnnotationComposer,
          $$RecommendationRequestsTableCreateCompanionBuilder,
          $$RecommendationRequestsTableUpdateCompanionBuilder,
          (
            RecommendationRequestRow,
            BaseReferences<
              _$AppDatabase,
              $RecommendationRequestsTable,
              RecommendationRequestRow
            >,
          ),
          RecommendationRequestRow,
          PrefetchHooks Function()
        > {
  $$RecommendationRequestsTableTableManager(
    _$AppDatabase db,
    $RecommendationRequestsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecommendationRequestsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$RecommendationRequestsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$RecommendationRequestsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> userId = const Value.absent(),
                Value<String> scopeKey = const Value.absent(),
                Value<String> requestKey = const Value.absent(),
                Value<String?> operationId = const Value.absent(),
                Value<RecommendationRequestPhase> phase = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<int?> quotaUnits = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecommendationRequestsCompanion(
                userId: userId,
                scopeKey: scopeKey,
                requestKey: requestKey,
                operationId: operationId,
                phase: phase,
                errorCode: errorCode,
                quotaUnits: quotaUnits,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String userId,
                required String scopeKey,
                required String requestKey,
                Value<String?> operationId = const Value.absent(),
                required RecommendationRequestPhase phase,
                Value<String?> errorCode = const Value.absent(),
                Value<int?> quotaUnits = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => RecommendationRequestsCompanion.insert(
                userId: userId,
                scopeKey: scopeKey,
                requestKey: requestKey,
                operationId: operationId,
                phase: phase,
                errorCode: errorCode,
                quotaUnits: quotaUnits,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $RecommendationRequestsTable,
                    RecommendationRequestRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $RecommendationRequestsTable,
                    RecommendationRequestRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecommendationRequestsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecommendationRequestsTable,
      RecommendationRequestRow,
      $$RecommendationRequestsTableFilterComposer,
      $$RecommendationRequestsTableOrderingComposer,
      $$RecommendationRequestsTableAnnotationComposer,
      $$RecommendationRequestsTableCreateCompanionBuilder,
      $$RecommendationRequestsTableUpdateCompanionBuilder,
      (
        RecommendationRequestRow,
        BaseReferences<
          _$AppDatabase,
          $RecommendationRequestsTable,
          RecommendationRequestRow
        >,
      ),
      RecommendationRequestRow,
      PrefetchHooks Function()
    >;
typedef $$WaterbodyTravelSnapshotsTableCreateCompanionBuilder =
    WaterbodyTravelSnapshotsCompanion Function({
      required String ownerId,
      required String contextKey,
      required String waterbodyId,
      required String payload,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$WaterbodyTravelSnapshotsTableUpdateCompanionBuilder =
    WaterbodyTravelSnapshotsCompanion Function({
      Value<String> ownerId,
      Value<String> contextKey,
      Value<String> waterbodyId,
      Value<String> payload,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$WaterbodyTravelSnapshotsTableFilterComposer
    extends Composer<_$AppDatabase, $WaterbodyTravelSnapshotsTable> {
  $$WaterbodyTravelSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contextKey => $composableBuilder(
    column: $table.contextKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WaterbodyTravelSnapshotsTableOrderingComposer
    extends Composer<_$AppDatabase, $WaterbodyTravelSnapshotsTable> {
  $$WaterbodyTravelSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contextKey => $composableBuilder(
    column: $table.contextKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WaterbodyTravelSnapshotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WaterbodyTravelSnapshotsTable> {
  $$WaterbodyTravelSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get contextKey => $composableBuilder(
    column: $table.contextKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get waterbodyId => $composableBuilder(
    column: $table.waterbodyId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$WaterbodyTravelSnapshotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WaterbodyTravelSnapshotsTable,
          WaterbodyTravelSnapshotRow,
          $$WaterbodyTravelSnapshotsTableFilterComposer,
          $$WaterbodyTravelSnapshotsTableOrderingComposer,
          $$WaterbodyTravelSnapshotsTableAnnotationComposer,
          $$WaterbodyTravelSnapshotsTableCreateCompanionBuilder,
          $$WaterbodyTravelSnapshotsTableUpdateCompanionBuilder,
          (
            WaterbodyTravelSnapshotRow,
            BaseReferences<
              _$AppDatabase,
              $WaterbodyTravelSnapshotsTable,
              WaterbodyTravelSnapshotRow
            >,
          ),
          WaterbodyTravelSnapshotRow,
          PrefetchHooks Function()
        > {
  $$WaterbodyTravelSnapshotsTableTableManager(
    _$AppDatabase db,
    $WaterbodyTravelSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WaterbodyTravelSnapshotsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$WaterbodyTravelSnapshotsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$WaterbodyTravelSnapshotsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> contextKey = const Value.absent(),
                Value<String> waterbodyId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WaterbodyTravelSnapshotsCompanion(
                ownerId: ownerId,
                contextKey: contextKey,
                waterbodyId: waterbodyId,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String contextKey,
                required String waterbodyId,
                required String payload,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => WaterbodyTravelSnapshotsCompanion.insert(
                ownerId: ownerId,
                contextKey: contextKey,
                waterbodyId: waterbodyId,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $WaterbodyTravelSnapshotsTable,
                    WaterbodyTravelSnapshotRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WaterbodyTravelSnapshotsTable,
                    WaterbodyTravelSnapshotRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WaterbodyTravelSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WaterbodyTravelSnapshotsTable,
      WaterbodyTravelSnapshotRow,
      $$WaterbodyTravelSnapshotsTableFilterComposer,
      $$WaterbodyTravelSnapshotsTableOrderingComposer,
      $$WaterbodyTravelSnapshotsTableAnnotationComposer,
      $$WaterbodyTravelSnapshotsTableCreateCompanionBuilder,
      $$WaterbodyTravelSnapshotsTableUpdateCompanionBuilder,
      (
        WaterbodyTravelSnapshotRow,
        BaseReferences<
          _$AppDatabase,
          $WaterbodyTravelSnapshotsTable,
          WaterbodyTravelSnapshotRow
        >,
      ),
      WaterbodyTravelSnapshotRow,
      PrefetchHooks Function()
    >;
typedef $$TripDraftsTableCreateCompanionBuilder = TripDraftsCompanion Function({
  required String ownerId,
  required String id,
  required String payload,
  Value<int?> version,
  required DateTime updatedAt,
  Value<int> rowid,
});
typedef $$TripDraftsTableUpdateCompanionBuilder = TripDraftsCompanion Function({
  Value<String> ownerId,
  Value<String> id,
  Value<String> payload,
  Value<int?> version,
  Value<DateTime> updatedAt,
  Value<int> rowid,
});

class $$TripDraftsTableFilterComposer
    extends Composer<_$AppDatabase, $TripDraftsTable> {
  $$TripDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TripDraftsTableOrderingComposer
    extends Composer<_$AppDatabase, $TripDraftsTable> {
  $$TripDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TripDraftsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TripDraftsTable> {
  $$TripDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$TripDraftsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TripDraftsTable,
          TripDraftRow,
          $$TripDraftsTableFilterComposer,
          $$TripDraftsTableOrderingComposer,
          $$TripDraftsTableAnnotationComposer,
          $$TripDraftsTableCreateCompanionBuilder,
          $$TripDraftsTableUpdateCompanionBuilder,
          (
            TripDraftRow,
            BaseReferences<_$AppDatabase, $TripDraftsTable, TripDraftRow>,
          ),
          TripDraftRow,
          PrefetchHooks Function()
        > {
  $$TripDraftsTableTableManager(_$AppDatabase db, $TripDraftsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TripDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TripDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TripDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TripDraftsCompanion(
                ownerId: ownerId,
                id: id,
                payload: payload,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String payload,
                Value<int?> version = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => TripDraftsCompanion.insert(
                ownerId: ownerId,
                id: id,
                payload: payload,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TripDraftsTable, TripDraftRow>(table),
                  BaseReferences<_$AppDatabase, $TripDraftsTable, TripDraftRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TripDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TripDraftsTable,
      TripDraftRow,
      $$TripDraftsTableFilterComposer,
      $$TripDraftsTableOrderingComposer,
      $$TripDraftsTableAnnotationComposer,
      $$TripDraftsTableCreateCompanionBuilder,
      $$TripDraftsTableUpdateCompanionBuilder,
      (
        TripDraftRow,
        BaseReferences<_$AppDatabase, $TripDraftsTable, TripDraftRow>,
      ),
      TripDraftRow,
      PrefetchHooks Function()
    >;
typedef $$TripFactSnapshotsTableCreateCompanionBuilder =
    TripFactSnapshotsCompanion Function({
      required String ownerId,
      required String tripId,
      required String contextKey,
      required String payload,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$TripFactSnapshotsTableUpdateCompanionBuilder =
    TripFactSnapshotsCompanion Function({
      Value<String> ownerId,
      Value<String> tripId,
      Value<String> contextKey,
      Value<String> payload,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$TripFactSnapshotsTableFilterComposer
    extends Composer<_$AppDatabase, $TripFactSnapshotsTable> {
  $$TripFactSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tripId => $composableBuilder(
    column: $table.tripId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contextKey => $composableBuilder(
    column: $table.contextKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TripFactSnapshotsTableOrderingComposer
    extends Composer<_$AppDatabase, $TripFactSnapshotsTable> {
  $$TripFactSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tripId => $composableBuilder(
    column: $table.tripId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contextKey => $composableBuilder(
    column: $table.contextKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TripFactSnapshotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TripFactSnapshotsTable> {
  $$TripFactSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get tripId =>
      $composableBuilder(column: $table.tripId, builder: (column) => column);

  GeneratedColumn<String> get contextKey => $composableBuilder(
    column: $table.contextKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$TripFactSnapshotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TripFactSnapshotsTable,
          TripFactSnapshotRow,
          $$TripFactSnapshotsTableFilterComposer,
          $$TripFactSnapshotsTableOrderingComposer,
          $$TripFactSnapshotsTableAnnotationComposer,
          $$TripFactSnapshotsTableCreateCompanionBuilder,
          $$TripFactSnapshotsTableUpdateCompanionBuilder,
          (
            TripFactSnapshotRow,
            BaseReferences<
              _$AppDatabase,
              $TripFactSnapshotsTable,
              TripFactSnapshotRow
            >,
          ),
          TripFactSnapshotRow,
          PrefetchHooks Function()
        > {
  $$TripFactSnapshotsTableTableManager(
    _$AppDatabase db,
    $TripFactSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TripFactSnapshotsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TripFactSnapshotsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TripFactSnapshotsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> tripId = const Value.absent(),
                Value<String> contextKey = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TripFactSnapshotsCompanion(
                ownerId: ownerId,
                tripId: tripId,
                contextKey: contextKey,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String tripId,
                required String contextKey,
                required String payload,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => TripFactSnapshotsCompanion.insert(
                ownerId: ownerId,
                tripId: tripId,
                contextKey: contextKey,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TripFactSnapshotsTable, TripFactSnapshotRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $TripFactSnapshotsTable,
                    TripFactSnapshotRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TripFactSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TripFactSnapshotsTable,
      TripFactSnapshotRow,
      $$TripFactSnapshotsTableFilterComposer,
      $$TripFactSnapshotsTableOrderingComposer,
      $$TripFactSnapshotsTableAnnotationComposer,
      $$TripFactSnapshotsTableCreateCompanionBuilder,
      $$TripFactSnapshotsTableUpdateCompanionBuilder,
      (
        TripFactSnapshotRow,
        BaseReferences<
          _$AppDatabase,
          $TripFactSnapshotsTable,
          TripFactSnapshotRow
        >,
      ),
      TripFactSnapshotRow,
      PrefetchHooks Function()
    >;
typedef $$TackleItemsTableCreateCompanionBuilder =
    TackleItemsCompanion Function({
      required String ownerId,
      required String id,
      required String payload,
      Value<int?> version,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$TackleItemsTableUpdateCompanionBuilder =
    TackleItemsCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> payload,
      Value<int?> version,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$TackleItemsTableFilterComposer
    extends Composer<_$AppDatabase, $TackleItemsTable> {
  $$TackleItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TackleItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $TackleItemsTable> {
  $$TackleItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TackleItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TackleItemsTable> {
  $$TackleItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$TackleItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TackleItemsTable,
          TackleItemRow,
          $$TackleItemsTableFilterComposer,
          $$TackleItemsTableOrderingComposer,
          $$TackleItemsTableAnnotationComposer,
          $$TackleItemsTableCreateCompanionBuilder,
          $$TackleItemsTableUpdateCompanionBuilder,
          (
            TackleItemRow,
            BaseReferences<_$AppDatabase, $TackleItemsTable, TackleItemRow>,
          ),
          TackleItemRow,
          PrefetchHooks Function()
        > {
  $$TackleItemsTableTableManager(_$AppDatabase db, $TackleItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TackleItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TackleItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TackleItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TackleItemsCompanion(
                ownerId: ownerId,
                id: id,
                payload: payload,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String payload,
                Value<int?> version = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => TackleItemsCompanion.insert(
                ownerId: ownerId,
                id: id,
                payload: payload,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TackleItemsTable, TackleItemRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $TackleItemsTable,
                    TackleItemRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TackleItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TackleItemsTable,
      TackleItemRow,
      $$TackleItemsTableFilterComposer,
      $$TackleItemsTableOrderingComposer,
      $$TackleItemsTableAnnotationComposer,
      $$TackleItemsTableCreateCompanionBuilder,
      $$TackleItemsTableUpdateCompanionBuilder,
      (
        TackleItemRow,
        BaseReferences<_$AppDatabase, $TackleItemsTable, TackleItemRow>,
      ),
      TackleItemRow,
      PrefetchHooks Function()
    >;
typedef $$TackleMediaIntentsTableCreateCompanionBuilder =
    TackleMediaIntentsCompanion Function({
      required String id,
      required String ownerId,
      required String tackleId,
      required String action,
      required String photoIds,
      required String payload,
      required String state,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$TackleMediaIntentsTableUpdateCompanionBuilder =
    TackleMediaIntentsCompanion Function({
      Value<String> id,
      Value<String> ownerId,
      Value<String> tackleId,
      Value<String> action,
      Value<String> photoIds,
      Value<String> payload,
      Value<String> state,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$TackleMediaIntentsTableFilterComposer
    extends Composer<_$AppDatabase, $TackleMediaIntentsTable> {
  $$TackleMediaIntentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tackleId => $composableBuilder(
    column: $table.tackleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get photoIds => $composableBuilder(
    column: $table.photoIds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TackleMediaIntentsTableOrderingComposer
    extends Composer<_$AppDatabase, $TackleMediaIntentsTable> {
  $$TackleMediaIntentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tackleId => $composableBuilder(
    column: $table.tackleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get photoIds => $composableBuilder(
    column: $table.photoIds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TackleMediaIntentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TackleMediaIntentsTable> {
  $$TackleMediaIntentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get tackleId =>
      $composableBuilder(column: $table.tackleId, builder: (column) => column);

  GeneratedColumn<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => column);

  GeneratedColumn<String> get photoIds =>
      $composableBuilder(column: $table.photoIds, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$TackleMediaIntentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TackleMediaIntentsTable,
          TackleMediaIntentRow,
          $$TackleMediaIntentsTableFilterComposer,
          $$TackleMediaIntentsTableOrderingComposer,
          $$TackleMediaIntentsTableAnnotationComposer,
          $$TackleMediaIntentsTableCreateCompanionBuilder,
          $$TackleMediaIntentsTableUpdateCompanionBuilder,
          (
            TackleMediaIntentRow,
            BaseReferences<
              _$AppDatabase,
              $TackleMediaIntentsTable,
              TackleMediaIntentRow
            >,
          ),
          TackleMediaIntentRow,
          PrefetchHooks Function()
        > {
  $$TackleMediaIntentsTableTableManager(
    _$AppDatabase db,
    $TackleMediaIntentsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TackleMediaIntentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TackleMediaIntentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TackleMediaIntentsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerId = const Value.absent(),
                Value<String> tackleId = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<String> photoIds = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TackleMediaIntentsCompanion(
                id: id,
                ownerId: ownerId,
                tackleId: tackleId,
                action: action,
                photoIds: photoIds,
                payload: payload,
                state: state,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerId,
                required String tackleId,
                required String action,
                required String photoIds,
                required String payload,
                required String state,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => TackleMediaIntentsCompanion.insert(
                id: id,
                ownerId: ownerId,
                tackleId: tackleId,
                action: action,
                photoIds: photoIds,
                payload: payload,
                state: state,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TackleMediaIntentsTable, TackleMediaIntentRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $TackleMediaIntentsTable,
                    TackleMediaIntentRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TackleMediaIntentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TackleMediaIntentsTable,
      TackleMediaIntentRow,
      $$TackleMediaIntentsTableFilterComposer,
      $$TackleMediaIntentsTableOrderingComposer,
      $$TackleMediaIntentsTableAnnotationComposer,
      $$TackleMediaIntentsTableCreateCompanionBuilder,
      $$TackleMediaIntentsTableUpdateCompanionBuilder,
      (
        TackleMediaIntentRow,
        BaseReferences<
          _$AppDatabase,
          $TackleMediaIntentsTable,
          TackleMediaIntentRow
        >,
      ),
      TackleMediaIntentRow,
      PrefetchHooks Function()
    >;
typedef $$TackleRecognitionsTableCreateCompanionBuilder =
    TackleRecognitionsCompanion Function({
      required String ownerId,
      required String id,
      required String payload,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$TackleRecognitionsTableUpdateCompanionBuilder =
    TackleRecognitionsCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> payload,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$TackleRecognitionsTableFilterComposer
    extends Composer<_$AppDatabase, $TackleRecognitionsTable> {
  $$TackleRecognitionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TackleRecognitionsTableOrderingComposer
    extends Composer<_$AppDatabase, $TackleRecognitionsTable> {
  $$TackleRecognitionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TackleRecognitionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TackleRecognitionsTable> {
  $$TackleRecognitionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$TackleRecognitionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TackleRecognitionsTable,
          TackleRecognitionRow,
          $$TackleRecognitionsTableFilterComposer,
          $$TackleRecognitionsTableOrderingComposer,
          $$TackleRecognitionsTableAnnotationComposer,
          $$TackleRecognitionsTableCreateCompanionBuilder,
          $$TackleRecognitionsTableUpdateCompanionBuilder,
          (
            TackleRecognitionRow,
            BaseReferences<
              _$AppDatabase,
              $TackleRecognitionsTable,
              TackleRecognitionRow
            >,
          ),
          TackleRecognitionRow,
          PrefetchHooks Function()
        > {
  $$TackleRecognitionsTableTableManager(
    _$AppDatabase db,
    $TackleRecognitionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TackleRecognitionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TackleRecognitionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TackleRecognitionsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TackleRecognitionsCompanion(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String payload,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => TackleRecognitionsCompanion.insert(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TackleRecognitionsTable, TackleRecognitionRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $TackleRecognitionsTable,
                    TackleRecognitionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TackleRecognitionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TackleRecognitionsTable,
      TackleRecognitionRow,
      $$TackleRecognitionsTableFilterComposer,
      $$TackleRecognitionsTableOrderingComposer,
      $$TackleRecognitionsTableAnnotationComposer,
      $$TackleRecognitionsTableCreateCompanionBuilder,
      $$TackleRecognitionsTableUpdateCompanionBuilder,
      (
        TackleRecognitionRow,
        BaseReferences<
          _$AppDatabase,
          $TackleRecognitionsTable,
          TackleRecognitionRow
        >,
      ),
      TackleRecognitionRow,
      PrefetchHooks Function()
    >;
typedef $$FishRecognitionsTableCreateCompanionBuilder =
    FishRecognitionsCompanion Function({
      required String ownerId,
      required String id,
      required String payload,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$FishRecognitionsTableUpdateCompanionBuilder =
    FishRecognitionsCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> payload,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$FishRecognitionsTableFilterComposer
    extends Composer<_$AppDatabase, $FishRecognitionsTable> {
  $$FishRecognitionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishRecognitionsTableOrderingComposer
    extends Composer<_$AppDatabase, $FishRecognitionsTable> {
  $$FishRecognitionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishRecognitionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishRecognitionsTable> {
  $$FishRecognitionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$FishRecognitionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishRecognitionsTable,
          FishRecognitionRow,
          $$FishRecognitionsTableFilterComposer,
          $$FishRecognitionsTableOrderingComposer,
          $$FishRecognitionsTableAnnotationComposer,
          $$FishRecognitionsTableCreateCompanionBuilder,
          $$FishRecognitionsTableUpdateCompanionBuilder,
          (
            FishRecognitionRow,
            BaseReferences<
              _$AppDatabase,
              $FishRecognitionsTable,
              FishRecognitionRow
            >,
          ),
          FishRecognitionRow,
          PrefetchHooks Function()
        > {
  $$FishRecognitionsTableTableManager(
    _$AppDatabase db,
    $FishRecognitionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishRecognitionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishRecognitionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishRecognitionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishRecognitionsCompanion(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String payload,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => FishRecognitionsCompanion.insert(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishRecognitionsTable, FishRecognitionRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FishRecognitionsTable,
                    FishRecognitionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishRecognitionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishRecognitionsTable,
      FishRecognitionRow,
      $$FishRecognitionsTableFilterComposer,
      $$FishRecognitionsTableOrderingComposer,
      $$FishRecognitionsTableAnnotationComposer,
      $$FishRecognitionsTableCreateCompanionBuilder,
      $$FishRecognitionsTableUpdateCompanionBuilder,
      (
        FishRecognitionRow,
        BaseReferences<
          _$AppDatabase,
          $FishRecognitionsTable,
          FishRecognitionRow
        >,
      ),
      FishRecognitionRow,
      PrefetchHooks Function()
    >;
typedef $$FishRecognitionReviewsTableCreateCompanionBuilder =
    FishRecognitionReviewsCompanion Function({
      required String ownerId,
      required String id,
      required String payload,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$FishRecognitionReviewsTableUpdateCompanionBuilder =
    FishRecognitionReviewsCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> payload,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$FishRecognitionReviewsTableFilterComposer
    extends Composer<_$AppDatabase, $FishRecognitionReviewsTable> {
  $$FishRecognitionReviewsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishRecognitionReviewsTableOrderingComposer
    extends Composer<_$AppDatabase, $FishRecognitionReviewsTable> {
  $$FishRecognitionReviewsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishRecognitionReviewsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishRecognitionReviewsTable> {
  $$FishRecognitionReviewsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$FishRecognitionReviewsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishRecognitionReviewsTable,
          FishRecognitionReviewRow,
          $$FishRecognitionReviewsTableFilterComposer,
          $$FishRecognitionReviewsTableOrderingComposer,
          $$FishRecognitionReviewsTableAnnotationComposer,
          $$FishRecognitionReviewsTableCreateCompanionBuilder,
          $$FishRecognitionReviewsTableUpdateCompanionBuilder,
          (
            FishRecognitionReviewRow,
            BaseReferences<
              _$AppDatabase,
              $FishRecognitionReviewsTable,
              FishRecognitionReviewRow
            >,
          ),
          FishRecognitionReviewRow,
          PrefetchHooks Function()
        > {
  $$FishRecognitionReviewsTableTableManager(
    _$AppDatabase db,
    $FishRecognitionReviewsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishRecognitionReviewsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$FishRecognitionReviewsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$FishRecognitionReviewsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishRecognitionReviewsCompanion(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String payload,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => FishRecognitionReviewsCompanion.insert(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $FishRecognitionReviewsTable,
                    FishRecognitionReviewRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FishRecognitionReviewsTable,
                    FishRecognitionReviewRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishRecognitionReviewsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishRecognitionReviewsTable,
      FishRecognitionReviewRow,
      $$FishRecognitionReviewsTableFilterComposer,
      $$FishRecognitionReviewsTableOrderingComposer,
      $$FishRecognitionReviewsTableAnnotationComposer,
      $$FishRecognitionReviewsTableCreateCompanionBuilder,
      $$FishRecognitionReviewsTableUpdateCompanionBuilder,
      (
        FishRecognitionReviewRow,
        BaseReferences<
          _$AppDatabase,
          $FishRecognitionReviewsTable,
          FishRecognitionReviewRow
        >,
      ),
      FishRecognitionReviewRow,
      PrefetchHooks Function()
    >;
typedef $$SpeciesCatalogSnapshotsTableCreateCompanionBuilder =
    SpeciesCatalogSnapshotsCompanion Function({
      required String id,
      required String version,
      required String metadata,
      required String state,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$SpeciesCatalogSnapshotsTableUpdateCompanionBuilder =
    SpeciesCatalogSnapshotsCompanion Function({
      Value<String> id,
      Value<String> version,
      Value<String> metadata,
      Value<String> state,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$SpeciesCatalogSnapshotsTableFilterComposer
    extends Composer<_$AppDatabase, $SpeciesCatalogSnapshotsTable> {
  $$SpeciesCatalogSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadata => $composableBuilder(
    column: $table.metadata,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SpeciesCatalogSnapshotsTableOrderingComposer
    extends Composer<_$AppDatabase, $SpeciesCatalogSnapshotsTable> {
  $$SpeciesCatalogSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadata => $composableBuilder(
    column: $table.metadata,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SpeciesCatalogSnapshotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpeciesCatalogSnapshotsTable> {
  $$SpeciesCatalogSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get metadata =>
      $composableBuilder(column: $table.metadata, builder: (column) => column);

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SpeciesCatalogSnapshotsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpeciesCatalogSnapshotsTable,
          SpeciesCatalogSnapshotRow,
          $$SpeciesCatalogSnapshotsTableFilterComposer,
          $$SpeciesCatalogSnapshotsTableOrderingComposer,
          $$SpeciesCatalogSnapshotsTableAnnotationComposer,
          $$SpeciesCatalogSnapshotsTableCreateCompanionBuilder,
          $$SpeciesCatalogSnapshotsTableUpdateCompanionBuilder,
          (
            SpeciesCatalogSnapshotRow,
            BaseReferences<
              _$AppDatabase,
              $SpeciesCatalogSnapshotsTable,
              SpeciesCatalogSnapshotRow
            >,
          ),
          SpeciesCatalogSnapshotRow,
          PrefetchHooks Function()
        > {
  $$SpeciesCatalogSnapshotsTableTableManager(
    _$AppDatabase db,
    $SpeciesCatalogSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpeciesCatalogSnapshotsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$SpeciesCatalogSnapshotsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$SpeciesCatalogSnapshotsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> version = const Value.absent(),
                Value<String> metadata = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SpeciesCatalogSnapshotsCompanion(
                id: id,
                version: version,
                metadata: metadata,
                state: state,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String version,
                required String metadata,
                required String state,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SpeciesCatalogSnapshotsCompanion.insert(
                id: id,
                version: version,
                metadata: metadata,
                state: state,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $SpeciesCatalogSnapshotsTable,
                    SpeciesCatalogSnapshotRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SpeciesCatalogSnapshotsTable,
                    SpeciesCatalogSnapshotRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SpeciesCatalogSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpeciesCatalogSnapshotsTable,
      SpeciesCatalogSnapshotRow,
      $$SpeciesCatalogSnapshotsTableFilterComposer,
      $$SpeciesCatalogSnapshotsTableOrderingComposer,
      $$SpeciesCatalogSnapshotsTableAnnotationComposer,
      $$SpeciesCatalogSnapshotsTableCreateCompanionBuilder,
      $$SpeciesCatalogSnapshotsTableUpdateCompanionBuilder,
      (
        SpeciesCatalogSnapshotRow,
        BaseReferences<
          _$AppDatabase,
          $SpeciesCatalogSnapshotsTable,
          SpeciesCatalogSnapshotRow
        >,
      ),
      SpeciesCatalogSnapshotRow,
      PrefetchHooks Function()
    >;
typedef $$SpeciesTaxaTableCreateCompanionBuilder =
    SpeciesTaxaCompanion Function({
      required String snapshotId,
      required String id,
      required String payload,
      required String searchText,
      Value<int> rowid,
    });
typedef $$SpeciesTaxaTableUpdateCompanionBuilder =
    SpeciesTaxaCompanion Function({
      Value<String> snapshotId,
      Value<String> id,
      Value<String> payload,
      Value<String> searchText,
      Value<int> rowid,
    });

class $$SpeciesTaxaTableFilterComposer
    extends Composer<_$AppDatabase, $SpeciesTaxaTable> {
  $$SpeciesTaxaTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get snapshotId => $composableBuilder(
    column: $table.snapshotId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get searchText => $composableBuilder(
    column: $table.searchText,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SpeciesTaxaTableOrderingComposer
    extends Composer<_$AppDatabase, $SpeciesTaxaTable> {
  $$SpeciesTaxaTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get snapshotId => $composableBuilder(
    column: $table.snapshotId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get searchText => $composableBuilder(
    column: $table.searchText,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SpeciesTaxaTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpeciesTaxaTable> {
  $$SpeciesTaxaTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get snapshotId => $composableBuilder(
    column: $table.snapshotId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get searchText => $composableBuilder(
    column: $table.searchText,
    builder: (column) => column,
  );
}

class $$SpeciesTaxaTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpeciesTaxaTable,
          SpeciesTaxonRow,
          $$SpeciesTaxaTableFilterComposer,
          $$SpeciesTaxaTableOrderingComposer,
          $$SpeciesTaxaTableAnnotationComposer,
          $$SpeciesTaxaTableCreateCompanionBuilder,
          $$SpeciesTaxaTableUpdateCompanionBuilder,
          (
            SpeciesTaxonRow,
            BaseReferences<_$AppDatabase, $SpeciesTaxaTable, SpeciesTaxonRow>,
          ),
          SpeciesTaxonRow,
          PrefetchHooks Function()
        > {
  $$SpeciesTaxaTableTableManager(_$AppDatabase db, $SpeciesTaxaTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpeciesTaxaTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SpeciesTaxaTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SpeciesTaxaTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> snapshotId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<String> searchText = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SpeciesTaxaCompanion(
                snapshotId: snapshotId,
                id: id,
                payload: payload,
                searchText: searchText,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String snapshotId,
                required String id,
                required String payload,
                required String searchText,
                Value<int> rowid = const Value.absent(),
              }) => SpeciesTaxaCompanion.insert(
                snapshotId: snapshotId,
                id: id,
                payload: payload,
                searchText: searchText,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SpeciesTaxaTable, SpeciesTaxonRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SpeciesTaxaTable,
                    SpeciesTaxonRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SpeciesTaxaTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpeciesTaxaTable,
      SpeciesTaxonRow,
      $$SpeciesTaxaTableFilterComposer,
      $$SpeciesTaxaTableOrderingComposer,
      $$SpeciesTaxaTableAnnotationComposer,
      $$SpeciesTaxaTableCreateCompanionBuilder,
      $$SpeciesTaxaTableUpdateCompanionBuilder,
      (
        SpeciesTaxonRow,
        BaseReferences<_$AppDatabase, $SpeciesTaxaTable, SpeciesTaxonRow>,
      ),
      SpeciesTaxonRow,
      PrefetchHooks Function()
    >;
typedef $$SpeciesCatalogStateTableCreateCompanionBuilder =
    SpeciesCatalogStateCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$SpeciesCatalogStateTableUpdateCompanionBuilder =
    SpeciesCatalogStateCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$SpeciesCatalogStateTableFilterComposer
    extends Composer<_$AppDatabase, $SpeciesCatalogStateTable> {
  $$SpeciesCatalogStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SpeciesCatalogStateTableOrderingComposer
    extends Composer<_$AppDatabase, $SpeciesCatalogStateTable> {
  $$SpeciesCatalogStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SpeciesCatalogStateTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpeciesCatalogStateTable> {
  $$SpeciesCatalogStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$SpeciesCatalogStateTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpeciesCatalogStateTable,
          SpeciesCatalogStateRow,
          $$SpeciesCatalogStateTableFilterComposer,
          $$SpeciesCatalogStateTableOrderingComposer,
          $$SpeciesCatalogStateTableAnnotationComposer,
          $$SpeciesCatalogStateTableCreateCompanionBuilder,
          $$SpeciesCatalogStateTableUpdateCompanionBuilder,
          (
            SpeciesCatalogStateRow,
            BaseReferences<
              _$AppDatabase,
              $SpeciesCatalogStateTable,
              SpeciesCatalogStateRow
            >,
          ),
          SpeciesCatalogStateRow,
          PrefetchHooks Function()
        > {
  $$SpeciesCatalogStateTableTableManager(
    _$AppDatabase db,
    $SpeciesCatalogStateTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpeciesCatalogStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SpeciesCatalogStateTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$SpeciesCatalogStateTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SpeciesCatalogStateCompanion(
                key: key,
                value: value,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => SpeciesCatalogStateCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $SpeciesCatalogStateTable,
                    SpeciesCatalogStateRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SpeciesCatalogStateTable,
                    SpeciesCatalogStateRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SpeciesCatalogStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpeciesCatalogStateTable,
      SpeciesCatalogStateRow,
      $$SpeciesCatalogStateTableFilterComposer,
      $$SpeciesCatalogStateTableOrderingComposer,
      $$SpeciesCatalogStateTableAnnotationComposer,
      $$SpeciesCatalogStateTableCreateCompanionBuilder,
      $$SpeciesCatalogStateTableUpdateCompanionBuilder,
      (
        SpeciesCatalogStateRow,
        BaseReferences<
          _$AppDatabase,
          $SpeciesCatalogStateTable,
          SpeciesCatalogStateRow
        >,
      ),
      SpeciesCatalogStateRow,
      PrefetchHooks Function()
    >;
typedef $$TackleCategoryCatalogsTableCreateCompanionBuilder =
    TackleCategoryCatalogsCompanion Function({
      required String key,
      required String payload,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$TackleCategoryCatalogsTableUpdateCompanionBuilder =
    TackleCategoryCatalogsCompanion Function({
      Value<String> key,
      Value<String> payload,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$TackleCategoryCatalogsTableFilterComposer
    extends Composer<_$AppDatabase, $TackleCategoryCatalogsTable> {
  $$TackleCategoryCatalogsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TackleCategoryCatalogsTableOrderingComposer
    extends Composer<_$AppDatabase, $TackleCategoryCatalogsTable> {
  $$TackleCategoryCatalogsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TackleCategoryCatalogsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TackleCategoryCatalogsTable> {
  $$TackleCategoryCatalogsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$TackleCategoryCatalogsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TackleCategoryCatalogsTable,
          TackleCategoryCatalogRow,
          $$TackleCategoryCatalogsTableFilterComposer,
          $$TackleCategoryCatalogsTableOrderingComposer,
          $$TackleCategoryCatalogsTableAnnotationComposer,
          $$TackleCategoryCatalogsTableCreateCompanionBuilder,
          $$TackleCategoryCatalogsTableUpdateCompanionBuilder,
          (
            TackleCategoryCatalogRow,
            BaseReferences<
              _$AppDatabase,
              $TackleCategoryCatalogsTable,
              TackleCategoryCatalogRow
            >,
          ),
          TackleCategoryCatalogRow,
          PrefetchHooks Function()
        > {
  $$TackleCategoryCatalogsTableTableManager(
    _$AppDatabase db,
    $TackleCategoryCatalogsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TackleCategoryCatalogsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$TackleCategoryCatalogsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$TackleCategoryCatalogsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TackleCategoryCatalogsCompanion(
                key: key,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String payload,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => TackleCategoryCatalogsCompanion.insert(
                key: key,
                payload: payload,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $TackleCategoryCatalogsTable,
                    TackleCategoryCatalogRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $TackleCategoryCatalogsTable,
                    TackleCategoryCatalogRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TackleCategoryCatalogsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TackleCategoryCatalogsTable,
      TackleCategoryCatalogRow,
      $$TackleCategoryCatalogsTableFilterComposer,
      $$TackleCategoryCatalogsTableOrderingComposer,
      $$TackleCategoryCatalogsTableAnnotationComposer,
      $$TackleCategoryCatalogsTableCreateCompanionBuilder,
      $$TackleCategoryCatalogsTableUpdateCompanionBuilder,
      (
        TackleCategoryCatalogRow,
        BaseReferences<
          _$AppDatabase,
          $TackleCategoryCatalogsTable,
          TackleCategoryCatalogRow
        >,
      ),
      TackleCategoryCatalogRow,
      PrefetchHooks Function()
    >;
typedef $$FishingSessionsTableCreateCompanionBuilder =
    FishingSessionsCompanion Function({
      required String ownerId,
      required String id,
      required String status,
      required String payload,
      required int version,
      required DateTime startedAt,
      Value<DateTime?> endedAt,
      Value<int> rowid,
    });
typedef $$FishingSessionsTableUpdateCompanionBuilder =
    FishingSessionsCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> status,
      Value<String> payload,
      Value<int> version,
      Value<DateTime> startedAt,
      Value<DateTime?> endedAt,
      Value<int> rowid,
    });

class $$FishingSessionsTableFilterComposer
    extends Composer<_$AppDatabase, $FishingSessionsTable> {
  $$FishingSessionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingSessionsTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingSessionsTable> {
  $$FishingSessionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingSessionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingSessionsTable> {
  $$FishingSessionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get endedAt =>
      $composableBuilder(column: $table.endedAt, builder: (column) => column);
}

class $$FishingSessionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingSessionsTable,
          FishingSessionRow,
          $$FishingSessionsTableFilterComposer,
          $$FishingSessionsTableOrderingComposer,
          $$FishingSessionsTableAnnotationComposer,
          $$FishingSessionsTableCreateCompanionBuilder,
          $$FishingSessionsTableUpdateCompanionBuilder,
          (
            FishingSessionRow,
            BaseReferences<
              _$AppDatabase,
              $FishingSessionsTable,
              FishingSessionRow
            >,
          ),
          FishingSessionRow,
          PrefetchHooks Function()
        > {
  $$FishingSessionsTableTableManager(
    _$AppDatabase db,
    $FishingSessionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingSessionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingSessionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingSessionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime> startedAt = const Value.absent(),
                Value<DateTime?> endedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingSessionsCompanion(
                ownerId: ownerId,
                id: id,
                status: status,
                payload: payload,
                version: version,
                startedAt: startedAt,
                endedAt: endedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String status,
                required String payload,
                required int version,
                required DateTime startedAt,
                Value<DateTime?> endedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingSessionsCompanion.insert(
                ownerId: ownerId,
                id: id,
                status: status,
                payload: payload,
                version: version,
                startedAt: startedAt,
                endedAt: endedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingSessionsTable, FishingSessionRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingSessionsTable,
                    FishingSessionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingSessionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingSessionsTable,
      FishingSessionRow,
      $$FishingSessionsTableFilterComposer,
      $$FishingSessionsTableOrderingComposer,
      $$FishingSessionsTableAnnotationComposer,
      $$FishingSessionsTableCreateCompanionBuilder,
      $$FishingSessionsTableUpdateCompanionBuilder,
      (
        FishingSessionRow,
        BaseReferences<_$AppDatabase, $FishingSessionsTable, FishingSessionRow>,
      ),
      FishingSessionRow,
      PrefetchHooks Function()
    >;
typedef $$FishingEventsTableCreateCompanionBuilder =
    FishingEventsCompanion Function({
      required String ownerId,
      required String id,
      required String sessionId,
      required int version,
      required int localOrdinal,
      required String type,
      required bool deleted,
      required DateTime occurredAt,
      required String payload,
      Value<int> rowid,
    });
typedef $$FishingEventsTableUpdateCompanionBuilder =
    FishingEventsCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> sessionId,
      Value<int> version,
      Value<int> localOrdinal,
      Value<String> type,
      Value<bool> deleted,
      Value<DateTime> occurredAt,
      Value<String> payload,
      Value<int> rowid,
    });

class $$FishingEventsTableFilterComposer
    extends Composer<_$AppDatabase, $FishingEventsTable> {
  $$FishingEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get localOrdinal => $composableBuilder(
    column: $table.localOrdinal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingEventsTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingEventsTable> {
  $$FishingEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get localOrdinal => $composableBuilder(
    column: $table.localOrdinal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingEventsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingEventsTable> {
  $$FishingEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sessionId =>
      $composableBuilder(column: $table.sessionId, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<int> get localOrdinal => $composableBuilder(
    column: $table.localOrdinal,
    builder: (column) => column,
  );

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<bool> get deleted =>
      $composableBuilder(column: $table.deleted, builder: (column) => column);

  GeneratedColumn<DateTime> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$FishingEventsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingEventsTable,
          FishingEventRow,
          $$FishingEventsTableFilterComposer,
          $$FishingEventsTableOrderingComposer,
          $$FishingEventsTableAnnotationComposer,
          $$FishingEventsTableCreateCompanionBuilder,
          $$FishingEventsTableUpdateCompanionBuilder,
          (
            FishingEventRow,
            BaseReferences<_$AppDatabase, $FishingEventsTable, FishingEventRow>,
          ),
          FishingEventRow,
          PrefetchHooks Function()
        > {
  $$FishingEventsTableTableManager(_$AppDatabase db, $FishingEventsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> sessionId = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> localOrdinal = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<bool> deleted = const Value.absent(),
                Value<DateTime> occurredAt = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingEventsCompanion(
                ownerId: ownerId,
                id: id,
                sessionId: sessionId,
                version: version,
                localOrdinal: localOrdinal,
                type: type,
                deleted: deleted,
                occurredAt: occurredAt,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String sessionId,
                required int version,
                required int localOrdinal,
                required String type,
                required bool deleted,
                required DateTime occurredAt,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => FishingEventsCompanion.insert(
                ownerId: ownerId,
                id: id,
                sessionId: sessionId,
                version: version,
                localOrdinal: localOrdinal,
                type: type,
                deleted: deleted,
                occurredAt: occurredAt,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingEventsTable, FishingEventRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingEventsTable,
                    FishingEventRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingEventsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingEventsTable,
      FishingEventRow,
      $$FishingEventsTableFilterComposer,
      $$FishingEventsTableOrderingComposer,
      $$FishingEventsTableAnnotationComposer,
      $$FishingEventsTableCreateCompanionBuilder,
      $$FishingEventsTableUpdateCompanionBuilder,
      (
        FishingEventRow,
        BaseReferences<_$AppDatabase, $FishingEventsTable, FishingEventRow>,
      ),
      FishingEventRow,
      PrefetchHooks Function()
    >;
typedef $$CatchDetailsTableCreateCompanionBuilder =
    CatchDetailsCompanion Function({
      required String ownerId,
      required String eventId,
      required String sessionId,
      required int version,
      required bool deleted,
      required String payload,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$CatchDetailsTableUpdateCompanionBuilder =
    CatchDetailsCompanion Function({
      Value<String> ownerId,
      Value<String> eventId,
      Value<String> sessionId,
      Value<int> version,
      Value<bool> deleted,
      Value<String> payload,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$CatchDetailsTableFilterComposer
    extends Composer<_$AppDatabase, $CatchDetailsTable> {
  $$CatchDetailsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CatchDetailsTableOrderingComposer
    extends Composer<_$AppDatabase, $CatchDetailsTable> {
  $$CatchDetailsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CatchDetailsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CatchDetailsTable> {
  $$CatchDetailsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get sessionId =>
      $composableBuilder(column: $table.sessionId, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<bool> get deleted =>
      $composableBuilder(column: $table.deleted, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$CatchDetailsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CatchDetailsTable,
          CatchDetailRow,
          $$CatchDetailsTableFilterComposer,
          $$CatchDetailsTableOrderingComposer,
          $$CatchDetailsTableAnnotationComposer,
          $$CatchDetailsTableCreateCompanionBuilder,
          $$CatchDetailsTableUpdateCompanionBuilder,
          (
            CatchDetailRow,
            BaseReferences<_$AppDatabase, $CatchDetailsTable, CatchDetailRow>,
          ),
          CatchDetailRow,
          PrefetchHooks Function()
        > {
  $$CatchDetailsTableTableManager(_$AppDatabase db, $CatchDetailsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CatchDetailsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CatchDetailsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CatchDetailsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> eventId = const Value.absent(),
                Value<String> sessionId = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<bool> deleted = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CatchDetailsCompanion(
                ownerId: ownerId,
                eventId: eventId,
                sessionId: sessionId,
                version: version,
                deleted: deleted,
                payload: payload,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String eventId,
                required String sessionId,
                required int version,
                required bool deleted,
                required String payload,
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => CatchDetailsCompanion.insert(
                ownerId: ownerId,
                eventId: eventId,
                sessionId: sessionId,
                version: version,
                deleted: deleted,
                payload: payload,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CatchDetailsTable, CatchDetailRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $CatchDetailsTable,
                    CatchDetailRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CatchDetailsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CatchDetailsTable,
      CatchDetailRow,
      $$CatchDetailsTableFilterComposer,
      $$CatchDetailsTableOrderingComposer,
      $$CatchDetailsTableAnnotationComposer,
      $$CatchDetailsTableCreateCompanionBuilder,
      $$CatchDetailsTableUpdateCompanionBuilder,
      (
        CatchDetailRow,
        BaseReferences<_$AppDatabase, $CatchDetailsTable, CatchDetailRow>,
      ),
      CatchDetailRow,
      PrefetchHooks Function()
    >;
typedef $$CatchPhotoLinksTableCreateCompanionBuilder =
    CatchPhotoLinksCompanion Function({
      required String ownerId,
      required String eventId,
      required String mediaId,
      required String scope,
      Value<int?> position,
      Value<int> rowid,
    });
typedef $$CatchPhotoLinksTableUpdateCompanionBuilder =
    CatchPhotoLinksCompanion Function({
      Value<String> ownerId,
      Value<String> eventId,
      Value<String> mediaId,
      Value<String> scope,
      Value<int?> position,
      Value<int> rowid,
    });

class $$CatchPhotoLinksTableFilterComposer
    extends Composer<_$AppDatabase, $CatchPhotoLinksTable> {
  $$CatchPhotoLinksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mediaId => $composableBuilder(
    column: $table.mediaId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CatchPhotoLinksTableOrderingComposer
    extends Composer<_$AppDatabase, $CatchPhotoLinksTable> {
  $$CatchPhotoLinksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mediaId => $composableBuilder(
    column: $table.mediaId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CatchPhotoLinksTableAnnotationComposer
    extends Composer<_$AppDatabase, $CatchPhotoLinksTable> {
  $$CatchPhotoLinksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$CatchPhotoLinksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CatchPhotoLinksTable,
          CatchPhotoLinkRow,
          $$CatchPhotoLinksTableFilterComposer,
          $$CatchPhotoLinksTableOrderingComposer,
          $$CatchPhotoLinksTableAnnotationComposer,
          $$CatchPhotoLinksTableCreateCompanionBuilder,
          $$CatchPhotoLinksTableUpdateCompanionBuilder,
          (
            CatchPhotoLinkRow,
            BaseReferences<
              _$AppDatabase,
              $CatchPhotoLinksTable,
              CatchPhotoLinkRow
            >,
          ),
          CatchPhotoLinkRow,
          PrefetchHooks Function()
        > {
  $$CatchPhotoLinksTableTableManager(
    _$AppDatabase db,
    $CatchPhotoLinksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CatchPhotoLinksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CatchPhotoLinksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CatchPhotoLinksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> eventId = const Value.absent(),
                Value<String> mediaId = const Value.absent(),
                Value<String> scope = const Value.absent(),
                Value<int?> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CatchPhotoLinksCompanion(
                ownerId: ownerId,
                eventId: eventId,
                mediaId: mediaId,
                scope: scope,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String eventId,
                required String mediaId,
                required String scope,
                Value<int?> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CatchPhotoLinksCompanion.insert(
                ownerId: ownerId,
                eventId: eventId,
                mediaId: mediaId,
                scope: scope,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CatchPhotoLinksTable, CatchPhotoLinkRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $CatchPhotoLinksTable,
                    CatchPhotoLinkRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CatchPhotoLinksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CatchPhotoLinksTable,
      CatchPhotoLinkRow,
      $$CatchPhotoLinksTableFilterComposer,
      $$CatchPhotoLinksTableOrderingComposer,
      $$CatchPhotoLinksTableAnnotationComposer,
      $$CatchPhotoLinksTableCreateCompanionBuilder,
      $$CatchPhotoLinksTableUpdateCompanionBuilder,
      (
        CatchPhotoLinkRow,
        BaseReferences<_$AppDatabase, $CatchPhotoLinksTable, CatchPhotoLinkRow>,
      ),
      CatchPhotoLinkRow,
      PrefetchHooks Function()
    >;
typedef $$MediaDeletionGuardsTableCreateCompanionBuilder =
    MediaDeletionGuardsCompanion Function({
      required String ownerId,
      required String mediaId,
      required String token,
      required DateTime createdAt,
      Value<String?> reason,
      Value<int> rowid,
    });
typedef $$MediaDeletionGuardsTableUpdateCompanionBuilder =
    MediaDeletionGuardsCompanion Function({
      Value<String> ownerId,
      Value<String> mediaId,
      Value<String> token,
      Value<DateTime> createdAt,
      Value<String?> reason,
      Value<int> rowid,
    });

class $$MediaDeletionGuardsTableFilterComposer
    extends Composer<_$AppDatabase, $MediaDeletionGuardsTable> {
  $$MediaDeletionGuardsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mediaId => $composableBuilder(
    column: $table.mediaId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get token => $composableBuilder(
    column: $table.token,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MediaDeletionGuardsTableOrderingComposer
    extends Composer<_$AppDatabase, $MediaDeletionGuardsTable> {
  $$MediaDeletionGuardsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mediaId => $composableBuilder(
    column: $table.mediaId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get token => $composableBuilder(
    column: $table.token,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MediaDeletionGuardsTableAnnotationComposer
    extends Composer<_$AppDatabase, $MediaDeletionGuardsTable> {
  $$MediaDeletionGuardsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<String> get token =>
      $composableBuilder(column: $table.token, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);
}

class $$MediaDeletionGuardsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MediaDeletionGuardsTable,
          MediaDeletionGuardRow,
          $$MediaDeletionGuardsTableFilterComposer,
          $$MediaDeletionGuardsTableOrderingComposer,
          $$MediaDeletionGuardsTableAnnotationComposer,
          $$MediaDeletionGuardsTableCreateCompanionBuilder,
          $$MediaDeletionGuardsTableUpdateCompanionBuilder,
          (
            MediaDeletionGuardRow,
            BaseReferences<
              _$AppDatabase,
              $MediaDeletionGuardsTable,
              MediaDeletionGuardRow
            >,
          ),
          MediaDeletionGuardRow,
          PrefetchHooks Function()
        > {
  $$MediaDeletionGuardsTableTableManager(
    _$AppDatabase db,
    $MediaDeletionGuardsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MediaDeletionGuardsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MediaDeletionGuardsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$MediaDeletionGuardsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> mediaId = const Value.absent(),
                Value<String> token = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<String?> reason = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MediaDeletionGuardsCompanion(
                ownerId: ownerId,
                mediaId: mediaId,
                token: token,
                createdAt: createdAt,
                reason: reason,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String mediaId,
                required String token,
                required DateTime createdAt,
                Value<String?> reason = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MediaDeletionGuardsCompanion.insert(
                ownerId: ownerId,
                mediaId: mediaId,
                token: token,
                createdAt: createdAt,
                reason: reason,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MediaDeletionGuardsTable, MediaDeletionGuardRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $MediaDeletionGuardsTable,
                    MediaDeletionGuardRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MediaDeletionGuardsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MediaDeletionGuardsTable,
      MediaDeletionGuardRow,
      $$MediaDeletionGuardsTableFilterComposer,
      $$MediaDeletionGuardsTableOrderingComposer,
      $$MediaDeletionGuardsTableAnnotationComposer,
      $$MediaDeletionGuardsTableCreateCompanionBuilder,
      $$MediaDeletionGuardsTableUpdateCompanionBuilder,
      (
        MediaDeletionGuardRow,
        BaseReferences<
          _$AppDatabase,
          $MediaDeletionGuardsTable,
          MediaDeletionGuardRow
        >,
      ),
      MediaDeletionGuardRow,
      PrefetchHooks Function()
    >;
typedef $$FishingAutoPreferencesTableCreateCompanionBuilder =
    FishingAutoPreferencesCompanion Function({
      required String ownerId,
      required bool enabled,
      required int version,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$FishingAutoPreferencesTableUpdateCompanionBuilder =
    FishingAutoPreferencesCompanion Function({
      Value<String> ownerId,
      Value<bool> enabled,
      Value<int> version,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$FishingAutoPreferencesTableFilterComposer
    extends Composer<_$AppDatabase, $FishingAutoPreferencesTable> {
  $$FishingAutoPreferencesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingAutoPreferencesTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingAutoPreferencesTable> {
  $$FishingAutoPreferencesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingAutoPreferencesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingAutoPreferencesTable> {
  $$FishingAutoPreferencesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$FishingAutoPreferencesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingAutoPreferencesTable,
          FishingAutoPreferenceRow,
          $$FishingAutoPreferencesTableFilterComposer,
          $$FishingAutoPreferencesTableOrderingComposer,
          $$FishingAutoPreferencesTableAnnotationComposer,
          $$FishingAutoPreferencesTableCreateCompanionBuilder,
          $$FishingAutoPreferencesTableUpdateCompanionBuilder,
          (
            FishingAutoPreferenceRow,
            BaseReferences<
              _$AppDatabase,
              $FishingAutoPreferencesTable,
              FishingAutoPreferenceRow
            >,
          ),
          FishingAutoPreferenceRow,
          PrefetchHooks Function()
        > {
  $$FishingAutoPreferencesTableTableManager(
    _$AppDatabase db,
    $FishingAutoPreferencesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingAutoPreferencesTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$FishingAutoPreferencesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$FishingAutoPreferencesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingAutoPreferencesCompanion(
                ownerId: ownerId,
                enabled: enabled,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required bool enabled,
                required int version,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => FishingAutoPreferencesCompanion.insert(
                ownerId: ownerId,
                enabled: enabled,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $FishingAutoPreferencesTable,
                    FishingAutoPreferenceRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingAutoPreferencesTable,
                    FishingAutoPreferenceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingAutoPreferencesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingAutoPreferencesTable,
      FishingAutoPreferenceRow,
      $$FishingAutoPreferencesTableFilterComposer,
      $$FishingAutoPreferencesTableOrderingComposer,
      $$FishingAutoPreferencesTableAnnotationComposer,
      $$FishingAutoPreferencesTableCreateCompanionBuilder,
      $$FishingAutoPreferencesTableUpdateCompanionBuilder,
      (
        FishingAutoPreferenceRow,
        BaseReferences<
          _$AppDatabase,
          $FishingAutoPreferencesTable,
          FishingAutoPreferenceRow
        >,
      ),
      FishingAutoPreferenceRow,
      PrefetchHooks Function()
    >;
typedef $$FishingAutoCandidatesTableCreateCompanionBuilder =
    FishingAutoCandidatesCompanion Function({
      required String ownerId,
      required String sessionId,
      required int version,
      required String payload,
      Value<int> rowid,
    });
typedef $$FishingAutoCandidatesTableUpdateCompanionBuilder =
    FishingAutoCandidatesCompanion Function({
      Value<String> ownerId,
      Value<String> sessionId,
      Value<int> version,
      Value<String> payload,
      Value<int> rowid,
    });

class $$FishingAutoCandidatesTableFilterComposer
    extends Composer<_$AppDatabase, $FishingAutoCandidatesTable> {
  $$FishingAutoCandidatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingAutoCandidatesTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingAutoCandidatesTable> {
  $$FishingAutoCandidatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingAutoCandidatesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingAutoCandidatesTable> {
  $$FishingAutoCandidatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get sessionId =>
      $composableBuilder(column: $table.sessionId, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$FishingAutoCandidatesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingAutoCandidatesTable,
          FishingAutoCandidateRow,
          $$FishingAutoCandidatesTableFilterComposer,
          $$FishingAutoCandidatesTableOrderingComposer,
          $$FishingAutoCandidatesTableAnnotationComposer,
          $$FishingAutoCandidatesTableCreateCompanionBuilder,
          $$FishingAutoCandidatesTableUpdateCompanionBuilder,
          (
            FishingAutoCandidateRow,
            BaseReferences<
              _$AppDatabase,
              $FishingAutoCandidatesTable,
              FishingAutoCandidateRow
            >,
          ),
          FishingAutoCandidateRow,
          PrefetchHooks Function()
        > {
  $$FishingAutoCandidatesTableTableManager(
    _$AppDatabase db,
    $FishingAutoCandidatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingAutoCandidatesTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$FishingAutoCandidatesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$FishingAutoCandidatesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> sessionId = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingAutoCandidatesCompanion(
                ownerId: ownerId,
                sessionId: sessionId,
                version: version,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String sessionId,
                required int version,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => FishingAutoCandidatesCompanion.insert(
                ownerId: ownerId,
                sessionId: sessionId,
                version: version,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $FishingAutoCandidatesTable,
                    FishingAutoCandidateRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingAutoCandidatesTable,
                    FishingAutoCandidateRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingAutoCandidatesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingAutoCandidatesTable,
      FishingAutoCandidateRow,
      $$FishingAutoCandidatesTableFilterComposer,
      $$FishingAutoCandidatesTableOrderingComposer,
      $$FishingAutoCandidatesTableAnnotationComposer,
      $$FishingAutoCandidatesTableCreateCompanionBuilder,
      $$FishingAutoCandidatesTableUpdateCompanionBuilder,
      (
        FishingAutoCandidateRow,
        BaseReferences<
          _$AppDatabase,
          $FishingAutoCandidatesTable,
          FishingAutoCandidateRow
        >,
      ),
      FishingAutoCandidateRow,
      PrefetchHooks Function()
    >;
typedef $$FishingCompletionEvidenceTableCreateCompanionBuilder =
    FishingCompletionEvidenceCompanion Function({
      required String ownerId,
      required String sessionId,
      required String payload,
      Value<int> rowid,
    });
typedef $$FishingCompletionEvidenceTableUpdateCompanionBuilder =
    FishingCompletionEvidenceCompanion Function({
      Value<String> ownerId,
      Value<String> sessionId,
      Value<String> payload,
      Value<int> rowid,
    });

class $$FishingCompletionEvidenceTableFilterComposer
    extends Composer<_$AppDatabase, $FishingCompletionEvidenceTable> {
  $$FishingCompletionEvidenceTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingCompletionEvidenceTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingCompletionEvidenceTable> {
  $$FishingCompletionEvidenceTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingCompletionEvidenceTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingCompletionEvidenceTable> {
  $$FishingCompletionEvidenceTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get sessionId =>
      $composableBuilder(column: $table.sessionId, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$FishingCompletionEvidenceTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingCompletionEvidenceTable,
          FishingCompletionEvidenceRow,
          $$FishingCompletionEvidenceTableFilterComposer,
          $$FishingCompletionEvidenceTableOrderingComposer,
          $$FishingCompletionEvidenceTableAnnotationComposer,
          $$FishingCompletionEvidenceTableCreateCompanionBuilder,
          $$FishingCompletionEvidenceTableUpdateCompanionBuilder,
          (
            FishingCompletionEvidenceRow,
            BaseReferences<
              _$AppDatabase,
              $FishingCompletionEvidenceTable,
              FishingCompletionEvidenceRow
            >,
          ),
          FishingCompletionEvidenceRow,
          PrefetchHooks Function()
        > {
  $$FishingCompletionEvidenceTableTableManager(
    _$AppDatabase db,
    $FishingCompletionEvidenceTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingCompletionEvidenceTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$FishingCompletionEvidenceTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$FishingCompletionEvidenceTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> sessionId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingCompletionEvidenceCompanion(
                ownerId: ownerId,
                sessionId: sessionId,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String sessionId,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => FishingCompletionEvidenceCompanion.insert(
                ownerId: ownerId,
                sessionId: sessionId,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $FishingCompletionEvidenceTable,
                    FishingCompletionEvidenceRow
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingCompletionEvidenceTable,
                    FishingCompletionEvidenceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingCompletionEvidenceTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingCompletionEvidenceTable,
      FishingCompletionEvidenceRow,
      $$FishingCompletionEvidenceTableFilterComposer,
      $$FishingCompletionEvidenceTableOrderingComposer,
      $$FishingCompletionEvidenceTableAnnotationComposer,
      $$FishingCompletionEvidenceTableCreateCompanionBuilder,
      $$FishingCompletionEvidenceTableUpdateCompanionBuilder,
      (
        FishingCompletionEvidenceRow,
        BaseReferences<
          _$AppDatabase,
          $FishingCompletionEvidenceTable,
          FishingCompletionEvidenceRow
        >,
      ),
      FishingCompletionEvidenceRow,
      PrefetchHooks Function()
    >;
typedef $$FishingPlacePhotosTableCreateCompanionBuilder =
    FishingPlacePhotosCompanion Function({
      required String ownerId,
      required String id,
      required String sessionId,
      required String mediaId,
      required int version,
      required bool deleted,
      required String payload,
      Value<int> rowid,
    });
typedef $$FishingPlacePhotosTableUpdateCompanionBuilder =
    FishingPlacePhotosCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> sessionId,
      Value<String> mediaId,
      Value<int> version,
      Value<bool> deleted,
      Value<String> payload,
      Value<int> rowid,
    });

class $$FishingPlacePhotosTableFilterComposer
    extends Composer<_$AppDatabase, $FishingPlacePhotosTable> {
  $$FishingPlacePhotosTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mediaId => $composableBuilder(
    column: $table.mediaId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingPlacePhotosTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingPlacePhotosTable> {
  $$FishingPlacePhotosTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sessionId => $composableBuilder(
    column: $table.sessionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mediaId => $composableBuilder(
    column: $table.mediaId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingPlacePhotosTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingPlacePhotosTable> {
  $$FishingPlacePhotosTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sessionId =>
      $composableBuilder(column: $table.sessionId, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<bool> get deleted =>
      $composableBuilder(column: $table.deleted, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$FishingPlacePhotosTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingPlacePhotosTable,
          FishingPlacePhotoRow,
          $$FishingPlacePhotosTableFilterComposer,
          $$FishingPlacePhotosTableOrderingComposer,
          $$FishingPlacePhotosTableAnnotationComposer,
          $$FishingPlacePhotosTableCreateCompanionBuilder,
          $$FishingPlacePhotosTableUpdateCompanionBuilder,
          (
            FishingPlacePhotoRow,
            BaseReferences<
              _$AppDatabase,
              $FishingPlacePhotosTable,
              FishingPlacePhotoRow
            >,
          ),
          FishingPlacePhotoRow,
          PrefetchHooks Function()
        > {
  $$FishingPlacePhotosTableTableManager(
    _$AppDatabase db,
    $FishingPlacePhotosTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingPlacePhotosTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingPlacePhotosTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingPlacePhotosTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> sessionId = const Value.absent(),
                Value<String> mediaId = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<bool> deleted = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingPlacePhotosCompanion(
                ownerId: ownerId,
                id: id,
                sessionId: sessionId,
                mediaId: mediaId,
                version: version,
                deleted: deleted,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String sessionId,
                required String mediaId,
                required int version,
                required bool deleted,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => FishingPlacePhotosCompanion.insert(
                ownerId: ownerId,
                id: id,
                sessionId: sessionId,
                mediaId: mediaId,
                version: version,
                deleted: deleted,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingPlacePhotosTable, FishingPlacePhotoRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingPlacePhotosTable,
                    FishingPlacePhotoRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingPlacePhotosTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingPlacePhotosTable,
      FishingPlacePhotoRow,
      $$FishingPlacePhotosTableFilterComposer,
      $$FishingPlacePhotosTableOrderingComposer,
      $$FishingPlacePhotosTableAnnotationComposer,
      $$FishingPlacePhotosTableCreateCompanionBuilder,
      $$FishingPlacePhotosTableUpdateCompanionBuilder,
      (
        FishingPlacePhotoRow,
        BaseReferences<
          _$AppDatabase,
          $FishingPlacePhotosTable,
          FishingPlacePhotoRow
        >,
      ),
      FishingPlacePhotoRow,
      PrefetchHooks Function()
    >;
typedef $$FishingCameraPosesTableCreateCompanionBuilder =
    FishingCameraPosesCompanion Function({
      required String ownerId,
      required String photoId,
      required String payload,
      Value<int> rowid,
    });
typedef $$FishingCameraPosesTableUpdateCompanionBuilder =
    FishingCameraPosesCompanion Function({
      Value<String> ownerId,
      Value<String> photoId,
      Value<String> payload,
      Value<int> rowid,
    });

class $$FishingCameraPosesTableFilterComposer
    extends Composer<_$AppDatabase, $FishingCameraPosesTable> {
  $$FishingCameraPosesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingCameraPosesTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingCameraPosesTable> {
  $$FishingCameraPosesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingCameraPosesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingCameraPosesTable> {
  $$FishingCameraPosesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get photoId =>
      $composableBuilder(column: $table.photoId, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$FishingCameraPosesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingCameraPosesTable,
          FishingCameraPoseRow,
          $$FishingCameraPosesTableFilterComposer,
          $$FishingCameraPosesTableOrderingComposer,
          $$FishingCameraPosesTableAnnotationComposer,
          $$FishingCameraPosesTableCreateCompanionBuilder,
          $$FishingCameraPosesTableUpdateCompanionBuilder,
          (
            FishingCameraPoseRow,
            BaseReferences<
              _$AppDatabase,
              $FishingCameraPosesTable,
              FishingCameraPoseRow
            >,
          ),
          FishingCameraPoseRow,
          PrefetchHooks Function()
        > {
  $$FishingCameraPosesTableTableManager(
    _$AppDatabase db,
    $FishingCameraPosesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingCameraPosesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingCameraPosesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingCameraPosesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> photoId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingCameraPosesCompanion(
                ownerId: ownerId,
                photoId: photoId,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String photoId,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => FishingCameraPosesCompanion.insert(
                ownerId: ownerId,
                photoId: photoId,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingCameraPosesTable, FishingCameraPoseRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingCameraPosesTable,
                    FishingCameraPoseRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingCameraPosesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingCameraPosesTable,
      FishingCameraPoseRow,
      $$FishingCameraPosesTableFilterComposer,
      $$FishingCameraPosesTableOrderingComposer,
      $$FishingCameraPosesTableAnnotationComposer,
      $$FishingCameraPosesTableCreateCompanionBuilder,
      $$FishingCameraPosesTableUpdateCompanionBuilder,
      (
        FishingCameraPoseRow,
        BaseReferences<
          _$AppDatabase,
          $FishingCameraPosesTable,
          FishingCameraPoseRow
        >,
      ),
      FishingCameraPoseRow,
      PrefetchHooks Function()
    >;
typedef $$PhotoAnalysesTableCreateCompanionBuilder =
    PhotoAnalysesCompanion Function({
      required String ownerId,
      required String id,
      required String payload,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$PhotoAnalysesTableUpdateCompanionBuilder =
    PhotoAnalysesCompanion Function({
      Value<String> ownerId,
      Value<String> id,
      Value<String> payload,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$PhotoAnalysesTableFilterComposer
    extends Composer<_$AppDatabase, $PhotoAnalysesTable> {
  $$PhotoAnalysesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PhotoAnalysesTableOrderingComposer
    extends Composer<_$AppDatabase, $PhotoAnalysesTable> {
  $$PhotoAnalysesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PhotoAnalysesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PhotoAnalysesTable> {
  $$PhotoAnalysesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PhotoAnalysesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PhotoAnalysesTable,
          PhotoAnalysisRow,
          $$PhotoAnalysesTableFilterComposer,
          $$PhotoAnalysesTableOrderingComposer,
          $$PhotoAnalysesTableAnnotationComposer,
          $$PhotoAnalysesTableCreateCompanionBuilder,
          $$PhotoAnalysesTableUpdateCompanionBuilder,
          (
            PhotoAnalysisRow,
            BaseReferences<
              _$AppDatabase,
              $PhotoAnalysesTable,
              PhotoAnalysisRow
            >,
          ),
          PhotoAnalysisRow,
          PrefetchHooks Function()
        > {
  $$PhotoAnalysesTableTableManager(_$AppDatabase db, $PhotoAnalysesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PhotoAnalysesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PhotoAnalysesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PhotoAnalysesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PhotoAnalysesCompanion(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String id,
                required String payload,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PhotoAnalysesCompanion.insert(
                ownerId: ownerId,
                id: id,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PhotoAnalysesTable, PhotoAnalysisRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PhotoAnalysesTable,
                    PhotoAnalysisRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PhotoAnalysesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PhotoAnalysesTable,
      PhotoAnalysisRow,
      $$PhotoAnalysesTableFilterComposer,
      $$PhotoAnalysesTableOrderingComposer,
      $$PhotoAnalysesTableAnnotationComposer,
      $$PhotoAnalysesTableCreateCompanionBuilder,
      $$PhotoAnalysesTableUpdateCompanionBuilder,
      (
        PhotoAnalysisRow,
        BaseReferences<_$AppDatabase, $PhotoAnalysesTable, PhotoAnalysisRow>,
      ),
      PhotoAnalysisRow,
      PrefetchHooks Function()
    >;
typedef $$FishingSyncRecordsTableCreateCompanionBuilder =
    FishingSyncRecordsCompanion Function({
      required String ownerId,
      required String entity,
      required String recordId,
      required String payload,
      Value<String?> baseline,
      Value<int?> serverVersion,
      Value<bool> dirty,
      Value<String?> opId,
      Value<String?> sentPayload,
      Value<String?> conflict,
      Value<String> failureHistory,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$FishingSyncRecordsTableUpdateCompanionBuilder =
    FishingSyncRecordsCompanion Function({
      Value<String> ownerId,
      Value<String> entity,
      Value<String> recordId,
      Value<String> payload,
      Value<String?> baseline,
      Value<int?> serverVersion,
      Value<bool> dirty,
      Value<String?> opId,
      Value<String?> sentPayload,
      Value<String?> conflict,
      Value<String> failureHistory,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$FishingSyncRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $FishingSyncRecordsTable> {
  $$FishingSyncRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recordId => $composableBuilder(
    column: $table.recordId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get baseline => $composableBuilder(
    column: $table.baseline,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get opId => $composableBuilder(
    column: $table.opId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sentPayload => $composableBuilder(
    column: $table.sentPayload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conflict => $composableBuilder(
    column: $table.conflict,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get failureHistory => $composableBuilder(
    column: $table.failureHistory,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingSyncRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingSyncRecordsTable> {
  $$FishingSyncRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recordId => $composableBuilder(
    column: $table.recordId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get baseline => $composableBuilder(
    column: $table.baseline,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get opId => $composableBuilder(
    column: $table.opId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sentPayload => $composableBuilder(
    column: $table.sentPayload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conflict => $composableBuilder(
    column: $table.conflict,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get failureHistory => $composableBuilder(
    column: $table.failureHistory,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingSyncRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingSyncRecordsTable> {
  $$FishingSyncRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get recordId =>
      $composableBuilder(column: $table.recordId, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get baseline =>
      $composableBuilder(column: $table.baseline, builder: (column) => column);

  GeneratedColumn<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get dirty =>
      $composableBuilder(column: $table.dirty, builder: (column) => column);

  GeneratedColumn<String> get opId =>
      $composableBuilder(column: $table.opId, builder: (column) => column);

  GeneratedColumn<String> get sentPayload => $composableBuilder(
    column: $table.sentPayload,
    builder: (column) => column,
  );

  GeneratedColumn<String> get conflict =>
      $composableBuilder(column: $table.conflict, builder: (column) => column);

  GeneratedColumn<String> get failureHistory => $composableBuilder(
    column: $table.failureHistory,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$FishingSyncRecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingSyncRecordsTable,
          FishingSyncRecordRow,
          $$FishingSyncRecordsTableFilterComposer,
          $$FishingSyncRecordsTableOrderingComposer,
          $$FishingSyncRecordsTableAnnotationComposer,
          $$FishingSyncRecordsTableCreateCompanionBuilder,
          $$FishingSyncRecordsTableUpdateCompanionBuilder,
          (
            FishingSyncRecordRow,
            BaseReferences<
              _$AppDatabase,
              $FishingSyncRecordsTable,
              FishingSyncRecordRow
            >,
          ),
          FishingSyncRecordRow,
          PrefetchHooks Function()
        > {
  $$FishingSyncRecordsTableTableManager(
    _$AppDatabase db,
    $FishingSyncRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingSyncRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingSyncRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingSyncRecordsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> entity = const Value.absent(),
                Value<String> recordId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<String?> baseline = const Value.absent(),
                Value<int?> serverVersion = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<String?> opId = const Value.absent(),
                Value<String?> sentPayload = const Value.absent(),
                Value<String?> conflict = const Value.absent(),
                Value<String> failureHistory = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingSyncRecordsCompanion(
                ownerId: ownerId,
                entity: entity,
                recordId: recordId,
                payload: payload,
                baseline: baseline,
                serverVersion: serverVersion,
                dirty: dirty,
                opId: opId,
                sentPayload: sentPayload,
                conflict: conflict,
                failureHistory: failureHistory,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String entity,
                required String recordId,
                required String payload,
                Value<String?> baseline = const Value.absent(),
                Value<int?> serverVersion = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<String?> opId = const Value.absent(),
                Value<String?> sentPayload = const Value.absent(),
                Value<String?> conflict = const Value.absent(),
                Value<String> failureHistory = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => FishingSyncRecordsCompanion.insert(
                ownerId: ownerId,
                entity: entity,
                recordId: recordId,
                payload: payload,
                baseline: baseline,
                serverVersion: serverVersion,
                dirty: dirty,
                opId: opId,
                sentPayload: sentPayload,
                conflict: conflict,
                failureHistory: failureHistory,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingSyncRecordsTable, FishingSyncRecordRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingSyncRecordsTable,
                    FishingSyncRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingSyncRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingSyncRecordsTable,
      FishingSyncRecordRow,
      $$FishingSyncRecordsTableFilterComposer,
      $$FishingSyncRecordsTableOrderingComposer,
      $$FishingSyncRecordsTableAnnotationComposer,
      $$FishingSyncRecordsTableCreateCompanionBuilder,
      $$FishingSyncRecordsTableUpdateCompanionBuilder,
      (
        FishingSyncRecordRow,
        BaseReferences<
          _$AppDatabase,
          $FishingSyncRecordsTable,
          FishingSyncRecordRow
        >,
      ),
      FishingSyncRecordRow,
      PrefetchHooks Function()
    >;
typedef $$FishingSyncInboxTableCreateCompanionBuilder =
    FishingSyncInboxCompanion Function({
      required String ownerId,
      required String entity,
      required String recordId,
      required int serverVersion,
      required String payload,
      Value<int> rowid,
    });
typedef $$FishingSyncInboxTableUpdateCompanionBuilder =
    FishingSyncInboxCompanion Function({
      Value<String> ownerId,
      Value<String> entity,
      Value<String> recordId,
      Value<int> serverVersion,
      Value<String> payload,
      Value<int> rowid,
    });

class $$FishingSyncInboxTableFilterComposer
    extends Composer<_$AppDatabase, $FishingSyncInboxTable> {
  $$FishingSyncInboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recordId => $composableBuilder(
    column: $table.recordId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingSyncInboxTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingSyncInboxTable> {
  $$FishingSyncInboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entity => $composableBuilder(
    column: $table.entity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recordId => $composableBuilder(
    column: $table.recordId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingSyncInboxTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingSyncInboxTable> {
  $$FishingSyncInboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get recordId =>
      $composableBuilder(column: $table.recordId, builder: (column) => column);

  GeneratedColumn<int> get serverVersion => $composableBuilder(
    column: $table.serverVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$FishingSyncInboxTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingSyncInboxTable,
          FishingSyncInboxRow,
          $$FishingSyncInboxTableFilterComposer,
          $$FishingSyncInboxTableOrderingComposer,
          $$FishingSyncInboxTableAnnotationComposer,
          $$FishingSyncInboxTableCreateCompanionBuilder,
          $$FishingSyncInboxTableUpdateCompanionBuilder,
          (
            FishingSyncInboxRow,
            BaseReferences<
              _$AppDatabase,
              $FishingSyncInboxTable,
              FishingSyncInboxRow
            >,
          ),
          FishingSyncInboxRow,
          PrefetchHooks Function()
        > {
  $$FishingSyncInboxTableTableManager(
    _$AppDatabase db,
    $FishingSyncInboxTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingSyncInboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingSyncInboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingSyncInboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> entity = const Value.absent(),
                Value<String> recordId = const Value.absent(),
                Value<int> serverVersion = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingSyncInboxCompanion(
                ownerId: ownerId,
                entity: entity,
                recordId: recordId,
                serverVersion: serverVersion,
                payload: payload,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String entity,
                required String recordId,
                required int serverVersion,
                required String payload,
                Value<int> rowid = const Value.absent(),
              }) => FishingSyncInboxCompanion.insert(
                ownerId: ownerId,
                entity: entity,
                recordId: recordId,
                serverVersion: serverVersion,
                payload: payload,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingSyncInboxTable, FishingSyncInboxRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingSyncInboxTable,
                    FishingSyncInboxRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingSyncInboxTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingSyncInboxTable,
      FishingSyncInboxRow,
      $$FishingSyncInboxTableFilterComposer,
      $$FishingSyncInboxTableOrderingComposer,
      $$FishingSyncInboxTableAnnotationComposer,
      $$FishingSyncInboxTableCreateCompanionBuilder,
      $$FishingSyncInboxTableUpdateCompanionBuilder,
      (
        FishingSyncInboxRow,
        BaseReferences<
          _$AppDatabase,
          $FishingSyncInboxTable,
          FishingSyncInboxRow
        >,
      ),
      FishingSyncInboxRow,
      PrefetchHooks Function()
    >;
typedef $$FishingSyncOwnersTableCreateCompanionBuilder =
    FishingSyncOwnersCompanion Function({
      required String ownerId,
      required String deviceId,
      Value<bool> baselineLoaded,
      Value<int> rowid,
    });
typedef $$FishingSyncOwnersTableUpdateCompanionBuilder =
    FishingSyncOwnersCompanion Function({
      Value<String> ownerId,
      Value<String> deviceId,
      Value<bool> baselineLoaded,
      Value<int> rowid,
    });

class $$FishingSyncOwnersTableFilterComposer
    extends Composer<_$AppDatabase, $FishingSyncOwnersTable> {
  $$FishingSyncOwnersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get baselineLoaded => $composableBuilder(
    column: $table.baselineLoaded,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FishingSyncOwnersTableOrderingComposer
    extends Composer<_$AppDatabase, $FishingSyncOwnersTable> {
  $$FishingSyncOwnersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get baselineLoaded => $composableBuilder(
    column: $table.baselineLoaded,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FishingSyncOwnersTableAnnotationComposer
    extends Composer<_$AppDatabase, $FishingSyncOwnersTable> {
  $$FishingSyncOwnersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<bool> get baselineLoaded => $composableBuilder(
    column: $table.baselineLoaded,
    builder: (column) => column,
  );
}

class $$FishingSyncOwnersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FishingSyncOwnersTable,
          FishingSyncOwnerRow,
          $$FishingSyncOwnersTableFilterComposer,
          $$FishingSyncOwnersTableOrderingComposer,
          $$FishingSyncOwnersTableAnnotationComposer,
          $$FishingSyncOwnersTableCreateCompanionBuilder,
          $$FishingSyncOwnersTableUpdateCompanionBuilder,
          (
            FishingSyncOwnerRow,
            BaseReferences<
              _$AppDatabase,
              $FishingSyncOwnersTable,
              FishingSyncOwnerRow
            >,
          ),
          FishingSyncOwnerRow,
          PrefetchHooks Function()
        > {
  $$FishingSyncOwnersTableTableManager(
    _$AppDatabase db,
    $FishingSyncOwnersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FishingSyncOwnersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FishingSyncOwnersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FishingSyncOwnersTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<bool> baselineLoaded = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingSyncOwnersCompanion(
                ownerId: ownerId,
                deviceId: deviceId,
                baselineLoaded: baselineLoaded,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerId,
                required String deviceId,
                Value<bool> baselineLoaded = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FishingSyncOwnersCompanion.insert(
                ownerId: ownerId,
                deviceId: deviceId,
                baselineLoaded: baselineLoaded,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FishingSyncOwnersTable, FishingSyncOwnerRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $FishingSyncOwnersTable,
                    FishingSyncOwnerRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FishingSyncOwnersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FishingSyncOwnersTable,
      FishingSyncOwnerRow,
      $$FishingSyncOwnersTableFilterComposer,
      $$FishingSyncOwnersTableOrderingComposer,
      $$FishingSyncOwnersTableAnnotationComposer,
      $$FishingSyncOwnersTableCreateCompanionBuilder,
      $$FishingSyncOwnersTableUpdateCompanionBuilder,
      (
        FishingSyncOwnerRow,
        BaseReferences<
          _$AppDatabase,
          $FishingSyncOwnersTable,
          FishingSyncOwnerRow
        >,
      ),
      FishingSyncOwnerRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ReliefSnapshotCachesTableTableManager get reliefSnapshotCaches =>
      $$ReliefSnapshotCachesTableTableManager(_db, _db.reliefSnapshotCaches);
  $$RecommendationFeedbackTableTableManager get recommendationFeedback =>
      $$RecommendationFeedbackTableTableManager(
        _db,
        _db.recommendationFeedback,
      );
  $$SyncStateTableTableManager get syncState =>
      $$SyncStateTableTableManager(_db, _db.syncState);
  $$OutboxTableTableManager get outbox =>
      $$OutboxTableTableManager(_db, _db.outbox);
  $$ProfilesTableTableManager get profiles =>
      $$ProfilesTableTableManager(_db, _db.profiles);
  $$PreferencesTableTableManager get preferences =>
      $$PreferencesTableTableManager(_db, _db.preferences);
  $$WeatherSnapshotsTableTableManager get weatherSnapshots =>
      $$WeatherSnapshotsTableTableManager(_db, _db.weatherSnapshots);
  $$WaterbodyCardsTableTableManager get waterbodyCards =>
      $$WaterbodyCardsTableTableManager(_db, _db.waterbodyCards);
  $$FavoriteWaterbodiesTableTableManager get favoriteWaterbodies =>
      $$FavoriteWaterbodiesTableTableManager(_db, _db.favoriteWaterbodies);
  $$CachedImagesTableTableManager get cachedImages =>
      $$CachedImagesTableTableManager(_db, _db.cachedImages);
  $$ActivityChecksTableTableManager get activityChecks =>
      $$ActivityChecksTableTableManager(_db, _db.activityChecks);
  $$WaterbodyFishSnapshotsTableTableManager get waterbodyFishSnapshots =>
      $$WaterbodyFishSnapshotsTableTableManager(
        _db,
        _db.waterbodyFishSnapshots,
      );
  $$RecommendationSnapshotsTableTableManager get recommendationSnapshots =>
      $$RecommendationSnapshotsTableTableManager(
        _db,
        _db.recommendationSnapshots,
      );
  $$RecommendationRequestsTableTableManager get recommendationRequests =>
      $$RecommendationRequestsTableTableManager(
        _db,
        _db.recommendationRequests,
      );
  $$WaterbodyTravelSnapshotsTableTableManager get waterbodyTravelSnapshots =>
      $$WaterbodyTravelSnapshotsTableTableManager(
        _db,
        _db.waterbodyTravelSnapshots,
      );
  $$TripDraftsTableTableManager get tripDrafts =>
      $$TripDraftsTableTableManager(_db, _db.tripDrafts);
  $$TripFactSnapshotsTableTableManager get tripFactSnapshots =>
      $$TripFactSnapshotsTableTableManager(_db, _db.tripFactSnapshots);
  $$TackleItemsTableTableManager get tackleItems =>
      $$TackleItemsTableTableManager(_db, _db.tackleItems);
  $$TackleMediaIntentsTableTableManager get tackleMediaIntents =>
      $$TackleMediaIntentsTableTableManager(_db, _db.tackleMediaIntents);
  $$TackleRecognitionsTableTableManager get tackleRecognitions =>
      $$TackleRecognitionsTableTableManager(_db, _db.tackleRecognitions);
  $$FishRecognitionsTableTableManager get fishRecognitions =>
      $$FishRecognitionsTableTableManager(_db, _db.fishRecognitions);
  $$FishRecognitionReviewsTableTableManager get fishRecognitionReviews =>
      $$FishRecognitionReviewsTableTableManager(
        _db,
        _db.fishRecognitionReviews,
      );
  $$SpeciesCatalogSnapshotsTableTableManager get speciesCatalogSnapshots =>
      $$SpeciesCatalogSnapshotsTableTableManager(
        _db,
        _db.speciesCatalogSnapshots,
      );
  $$SpeciesTaxaTableTableManager get speciesTaxa =>
      $$SpeciesTaxaTableTableManager(_db, _db.speciesTaxa);
  $$SpeciesCatalogStateTableTableManager get speciesCatalogState =>
      $$SpeciesCatalogStateTableTableManager(_db, _db.speciesCatalogState);
  $$TackleCategoryCatalogsTableTableManager get tackleCategoryCatalogs =>
      $$TackleCategoryCatalogsTableTableManager(
        _db,
        _db.tackleCategoryCatalogs,
      );
  $$FishingSessionsTableTableManager get fishingSessions =>
      $$FishingSessionsTableTableManager(_db, _db.fishingSessions);
  $$FishingEventsTableTableManager get fishingEvents =>
      $$FishingEventsTableTableManager(_db, _db.fishingEvents);
  $$CatchDetailsTableTableManager get catchDetails =>
      $$CatchDetailsTableTableManager(_db, _db.catchDetails);
  $$CatchPhotoLinksTableTableManager get catchPhotoLinks =>
      $$CatchPhotoLinksTableTableManager(_db, _db.catchPhotoLinks);
  $$MediaDeletionGuardsTableTableManager get mediaDeletionGuards =>
      $$MediaDeletionGuardsTableTableManager(_db, _db.mediaDeletionGuards);
  $$FishingAutoPreferencesTableTableManager get fishingAutoPreferences =>
      $$FishingAutoPreferencesTableTableManager(
        _db,
        _db.fishingAutoPreferences,
      );
  $$FishingAutoCandidatesTableTableManager get fishingAutoCandidates =>
      $$FishingAutoCandidatesTableTableManager(_db, _db.fishingAutoCandidates);
  $$FishingCompletionEvidenceTableTableManager get fishingCompletionEvidence =>
      $$FishingCompletionEvidenceTableTableManager(
        _db,
        _db.fishingCompletionEvidence,
      );
  $$FishingPlacePhotosTableTableManager get fishingPlacePhotos =>
      $$FishingPlacePhotosTableTableManager(_db, _db.fishingPlacePhotos);
  $$FishingCameraPosesTableTableManager get fishingCameraPoses =>
      $$FishingCameraPosesTableTableManager(_db, _db.fishingCameraPoses);
  $$PhotoAnalysesTableTableManager get photoAnalyses =>
      $$PhotoAnalysesTableTableManager(_db, _db.photoAnalyses);
  $$FishingSyncRecordsTableTableManager get fishingSyncRecords =>
      $$FishingSyncRecordsTableTableManager(_db, _db.fishingSyncRecords);
  $$FishingSyncInboxTableTableManager get fishingSyncInbox =>
      $$FishingSyncInboxTableTableManager(_db, _db.fishingSyncInbox);
  $$FishingSyncOwnersTableTableManager get fishingSyncOwners =>
      $$FishingSyncOwnersTableTableManager(_db, _db.fishingSyncOwners);
}
