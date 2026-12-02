// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_vault.dart';

// ignore_for_file: type=lint
class $VaultAssetsTable extends VaultAssets
    with TableInfo<$VaultAssetsTable, VaultAsset> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VaultAssetsTable(this.attachedDatabase, [this._alias]);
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
  List<GeneratedColumn> get $columns => [id, ownerId, payload, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vault_assets';
  @override
  VerificationContext validateIntegrity(
    Insertable<VaultAsset> instance, {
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
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VaultAsset map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VaultAsset(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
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
  $VaultAssetsTable createAlias(String alias) {
    return $VaultAssetsTable(attachedDatabase, alias);
  }
}

class VaultAsset extends DataClass implements Insertable<VaultAsset> {
  final String id;
  final String ownerId;
  final String payload;
  final DateTime updatedAt;
  const VaultAsset({
    required this.id,
    required this.ownerId,
    required this.payload,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_id'] = Variable<String>(ownerId);
    map['payload'] = Variable<String>(payload);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  VaultAssetsCompanion toCompanion(bool nullToAbsent) {
    return VaultAssetsCompanion(
      id: Value(id),
      ownerId: Value(ownerId),
      payload: Value(payload),
      updatedAt: Value(updatedAt),
    );
  }

  factory VaultAsset.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VaultAsset(
      id: serializer.fromJson<String>(json['id']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      payload: serializer.fromJson<String>(json['payload']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerId': serializer.toJson<String>(ownerId),
      'payload': serializer.toJson<String>(payload),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  VaultAsset copyWith({
    String? id,
    String? ownerId,
    String? payload,
    DateTime? updatedAt,
  }) => VaultAsset(
    id: id ?? this.id,
    ownerId: ownerId ?? this.ownerId,
    payload: payload ?? this.payload,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  VaultAsset copyWithCompanion(VaultAssetsCompanion data) {
    return VaultAsset(
      id: data.id.present ? data.id.value : this.id,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      payload: data.payload.present ? data.payload.value : this.payload,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VaultAsset(')
          ..write('id: $id, ')
          ..write('ownerId: $ownerId, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, ownerId, payload, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VaultAsset &&
          other.id == this.id &&
          other.ownerId == this.ownerId &&
          other.payload == this.payload &&
          other.updatedAt == this.updatedAt);
}

class VaultAssetsCompanion extends UpdateCompanion<VaultAsset> {
  final Value<String> id;
  final Value<String> ownerId;
  final Value<String> payload;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const VaultAssetsCompanion({
    this.id = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.payload = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  VaultAssetsCompanion.insert({
    required String id,
    required String ownerId,
    required String payload,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerId = Value(ownerId),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<VaultAsset> custom({
    Expression<String>? id,
    Expression<String>? ownerId,
    Expression<String>? payload,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerId != null) 'owner_id': ownerId,
      if (payload != null) 'payload': payload,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  VaultAssetsCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerId,
    Value<String>? payload,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return VaultAssetsCompanion(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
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
    return (StringBuffer('VaultAssetsCompanion(')
          ..write('id: $id, ')
          ..write('ownerId: $ownerId, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $VaultJobsTable extends VaultJobs
    with TableInfo<$VaultJobsTable, VaultJob> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VaultJobsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _assetIdMeta = const VerificationMeta(
    'assetId',
  );
  @override
  late final GeneratedColumn<String> assetId = GeneratedColumn<String>(
    'asset_id',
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
  List<GeneratedColumn> get $columns => [assetId, ownerId, payload, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vault_jobs';
  @override
  VerificationContext validateIntegrity(
    Insertable<VaultJob> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('asset_id')) {
      context.handle(
        _assetIdMeta,
        assetId.isAcceptableOrUnknown(data['asset_id']!, _assetIdMeta),
      );
    } else if (isInserting) {
      context.missing(_assetIdMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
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
  Set<GeneratedColumn> get $primaryKey => {assetId};
  @override
  VaultJob map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VaultJob(
      assetId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}asset_id'],
      )!,
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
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
  $VaultJobsTable createAlias(String alias) {
    return $VaultJobsTable(attachedDatabase, alias);
  }
}

class VaultJob extends DataClass implements Insertable<VaultJob> {
  final String assetId;
  final String ownerId;
  final String payload;
  final DateTime updatedAt;
  const VaultJob({
    required this.assetId,
    required this.ownerId,
    required this.payload,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['asset_id'] = Variable<String>(assetId);
    map['owner_id'] = Variable<String>(ownerId);
    map['payload'] = Variable<String>(payload);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  VaultJobsCompanion toCompanion(bool nullToAbsent) {
    return VaultJobsCompanion(
      assetId: Value(assetId),
      ownerId: Value(ownerId),
      payload: Value(payload),
      updatedAt: Value(updatedAt),
    );
  }

  factory VaultJob.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VaultJob(
      assetId: serializer.fromJson<String>(json['assetId']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      payload: serializer.fromJson<String>(json['payload']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'assetId': serializer.toJson<String>(assetId),
      'ownerId': serializer.toJson<String>(ownerId),
      'payload': serializer.toJson<String>(payload),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  VaultJob copyWith({
    String? assetId,
    String? ownerId,
    String? payload,
    DateTime? updatedAt,
  }) => VaultJob(
    assetId: assetId ?? this.assetId,
    ownerId: ownerId ?? this.ownerId,
    payload: payload ?? this.payload,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  VaultJob copyWithCompanion(VaultJobsCompanion data) {
    return VaultJob(
      assetId: data.assetId.present ? data.assetId.value : this.assetId,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      payload: data.payload.present ? data.payload.value : this.payload,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VaultJob(')
          ..write('assetId: $assetId, ')
          ..write('ownerId: $ownerId, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(assetId, ownerId, payload, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VaultJob &&
          other.assetId == this.assetId &&
          other.ownerId == this.ownerId &&
          other.payload == this.payload &&
          other.updatedAt == this.updatedAt);
}

class VaultJobsCompanion extends UpdateCompanion<VaultJob> {
  final Value<String> assetId;
  final Value<String> ownerId;
  final Value<String> payload;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const VaultJobsCompanion({
    this.assetId = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.payload = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  VaultJobsCompanion.insert({
    required String assetId,
    required String ownerId,
    required String payload,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : assetId = Value(assetId),
       ownerId = Value(ownerId),
       payload = Value(payload),
       updatedAt = Value(updatedAt);
  static Insertable<VaultJob> custom({
    Expression<String>? assetId,
    Expression<String>? ownerId,
    Expression<String>? payload,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (assetId != null) 'asset_id': assetId,
      if (ownerId != null) 'owner_id': ownerId,
      if (payload != null) 'payload': payload,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  VaultJobsCompanion copyWith({
    Value<String>? assetId,
    Value<String>? ownerId,
    Value<String>? payload,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return VaultJobsCompanion(
      assetId: assetId ?? this.assetId,
      ownerId: ownerId ?? this.ownerId,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (assetId.present) {
      map['asset_id'] = Variable<String>(assetId.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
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
    return (StringBuffer('VaultJobsCompanion(')
          ..write('assetId: $assetId, ')
          ..write('ownerId: $ownerId, ')
          ..write('payload: $payload, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $VaultSettingsTable extends VaultSettings
    with TableInfo<$VaultSettingsTable, VaultSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VaultSettingsTable(this.attachedDatabase, [this._alias]);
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
  static const String $name = 'vault_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<VaultSetting> instance, {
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
  VaultSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VaultSetting(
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
  $VaultSettingsTable createAlias(String alias) {
    return $VaultSettingsTable(attachedDatabase, alias);
  }
}

class VaultSetting extends DataClass implements Insertable<VaultSetting> {
  final String key;
  final String value;
  const VaultSetting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  VaultSettingsCompanion toCompanion(bool nullToAbsent) {
    return VaultSettingsCompanion(key: Value(key), value: Value(value));
  }

  factory VaultSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VaultSetting(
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

  VaultSetting copyWith({String? key, String? value}) =>
      VaultSetting(key: key ?? this.key, value: value ?? this.value);
  VaultSetting copyWithCompanion(VaultSettingsCompanion data) {
    return VaultSetting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VaultSetting(')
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
      (other is VaultSetting &&
          other.key == this.key &&
          other.value == this.value);
}

class VaultSettingsCompanion extends UpdateCompanion<VaultSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const VaultSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  VaultSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<VaultSetting> custom({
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

  VaultSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return VaultSettingsCompanion(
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
    return (StringBuffer('VaultSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$MediaVault extends GeneratedDatabase {
  _$MediaVault(QueryExecutor e) : super(e);
  $MediaVaultManager get managers => $MediaVaultManager(this);
  late final $VaultAssetsTable vaultAssets = $VaultAssetsTable(this);
  late final $VaultJobsTable vaultJobs = $VaultJobsTable(this);
  late final $VaultSettingsTable vaultSettings = $VaultSettingsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    vaultAssets,
    vaultJobs,
    vaultSettings,
  ];
  @override
  DriftDatabaseOptions get options =>
      const DriftDatabaseOptions(storeDateTimeAsText: true);
}

typedef $$VaultAssetsTableCreateCompanionBuilder =
    VaultAssetsCompanion Function({
      required String id,
      required String ownerId,
      required String payload,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$VaultAssetsTableUpdateCompanionBuilder =
    VaultAssetsCompanion Function({
      Value<String> id,
      Value<String> ownerId,
      Value<String> payload,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$VaultAssetsTableFilterComposer
    extends Composer<_$MediaVault, $VaultAssetsTable> {
  $$VaultAssetsTableFilterComposer({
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

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$VaultAssetsTableOrderingComposer
    extends Composer<_$MediaVault, $VaultAssetsTable> {
  $$VaultAssetsTableOrderingComposer({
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

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$VaultAssetsTableAnnotationComposer
    extends Composer<_$MediaVault, $VaultAssetsTable> {
  $$VaultAssetsTableAnnotationComposer({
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

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$VaultAssetsTableTableManager
    extends
        RootTableManager<
          _$MediaVault,
          $VaultAssetsTable,
          VaultAsset,
          $$VaultAssetsTableFilterComposer,
          $$VaultAssetsTableOrderingComposer,
          $$VaultAssetsTableAnnotationComposer,
          $$VaultAssetsTableCreateCompanionBuilder,
          $$VaultAssetsTableUpdateCompanionBuilder,
          (
            VaultAsset,
            BaseReferences<_$MediaVault, $VaultAssetsTable, VaultAsset>,
          ),
          VaultAsset,
          PrefetchHooks Function()
        > {
  $$VaultAssetsTableTableManager(_$MediaVault db, $VaultAssetsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VaultAssetsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VaultAssetsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VaultAssetsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => VaultAssetsCompanion(
                id: id,
                ownerId: ownerId,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerId,
                required String payload,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => VaultAssetsCompanion.insert(
                id: id,
                ownerId: ownerId,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VaultAssetsTable, VaultAsset>(table),
                  BaseReferences<_$MediaVault, $VaultAssetsTable, VaultAsset>(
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

typedef $$VaultAssetsTableProcessedTableManager =
    ProcessedTableManager<
      _$MediaVault,
      $VaultAssetsTable,
      VaultAsset,
      $$VaultAssetsTableFilterComposer,
      $$VaultAssetsTableOrderingComposer,
      $$VaultAssetsTableAnnotationComposer,
      $$VaultAssetsTableCreateCompanionBuilder,
      $$VaultAssetsTableUpdateCompanionBuilder,
      (VaultAsset, BaseReferences<_$MediaVault, $VaultAssetsTable, VaultAsset>),
      VaultAsset,
      PrefetchHooks Function()
    >;
typedef $$VaultJobsTableCreateCompanionBuilder = VaultJobsCompanion Function({
  required String assetId,
  required String ownerId,
  required String payload,
  required DateTime updatedAt,
  Value<int> rowid,
});
typedef $$VaultJobsTableUpdateCompanionBuilder = VaultJobsCompanion Function({
  Value<String> assetId,
  Value<String> ownerId,
  Value<String> payload,
  Value<DateTime> updatedAt,
  Value<int> rowid,
});

class $$VaultJobsTableFilterComposer
    extends Composer<_$MediaVault, $VaultJobsTable> {
  $$VaultJobsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get assetId => $composableBuilder(
    column: $table.assetId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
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

class $$VaultJobsTableOrderingComposer
    extends Composer<_$MediaVault, $VaultJobsTable> {
  $$VaultJobsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get assetId => $composableBuilder(
    column: $table.assetId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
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

class $$VaultJobsTableAnnotationComposer
    extends Composer<_$MediaVault, $VaultJobsTable> {
  $$VaultJobsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get assetId =>
      $composableBuilder(column: $table.assetId, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$VaultJobsTableTableManager
    extends
        RootTableManager<
          _$MediaVault,
          $VaultJobsTable,
          VaultJob,
          $$VaultJobsTableFilterComposer,
          $$VaultJobsTableOrderingComposer,
          $$VaultJobsTableAnnotationComposer,
          $$VaultJobsTableCreateCompanionBuilder,
          $$VaultJobsTableUpdateCompanionBuilder,
          (VaultJob, BaseReferences<_$MediaVault, $VaultJobsTable, VaultJob>),
          VaultJob,
          PrefetchHooks Function()
        > {
  $$VaultJobsTableTableManager(_$MediaVault db, $VaultJobsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VaultJobsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VaultJobsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VaultJobsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> assetId = const Value.absent(),
                Value<String> ownerId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => VaultJobsCompanion(
                assetId: assetId,
                ownerId: ownerId,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String assetId,
                required String ownerId,
                required String payload,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => VaultJobsCompanion.insert(
                assetId: assetId,
                ownerId: ownerId,
                payload: payload,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VaultJobsTable, VaultJob>(table),
                  BaseReferences<_$MediaVault, $VaultJobsTable, VaultJob>(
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

typedef $$VaultJobsTableProcessedTableManager =
    ProcessedTableManager<
      _$MediaVault,
      $VaultJobsTable,
      VaultJob,
      $$VaultJobsTableFilterComposer,
      $$VaultJobsTableOrderingComposer,
      $$VaultJobsTableAnnotationComposer,
      $$VaultJobsTableCreateCompanionBuilder,
      $$VaultJobsTableUpdateCompanionBuilder,
      (VaultJob, BaseReferences<_$MediaVault, $VaultJobsTable, VaultJob>),
      VaultJob,
      PrefetchHooks Function()
    >;
typedef $$VaultSettingsTableCreateCompanionBuilder =
    VaultSettingsCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$VaultSettingsTableUpdateCompanionBuilder =
    VaultSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$VaultSettingsTableFilterComposer
    extends Composer<_$MediaVault, $VaultSettingsTable> {
  $$VaultSettingsTableFilterComposer({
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

class $$VaultSettingsTableOrderingComposer
    extends Composer<_$MediaVault, $VaultSettingsTable> {
  $$VaultSettingsTableOrderingComposer({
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

class $$VaultSettingsTableAnnotationComposer
    extends Composer<_$MediaVault, $VaultSettingsTable> {
  $$VaultSettingsTableAnnotationComposer({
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

class $$VaultSettingsTableTableManager
    extends
        RootTableManager<
          _$MediaVault,
          $VaultSettingsTable,
          VaultSetting,
          $$VaultSettingsTableFilterComposer,
          $$VaultSettingsTableOrderingComposer,
          $$VaultSettingsTableAnnotationComposer,
          $$VaultSettingsTableCreateCompanionBuilder,
          $$VaultSettingsTableUpdateCompanionBuilder,
          (
            VaultSetting,
            BaseReferences<_$MediaVault, $VaultSettingsTable, VaultSetting>,
          ),
          VaultSetting,
          PrefetchHooks Function()
        > {
  $$VaultSettingsTableTableManager(_$MediaVault db, $VaultSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VaultSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VaultSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VaultSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => VaultSettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => VaultSettingsCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VaultSettingsTable, VaultSetting>(table),
                  BaseReferences<
                    _$MediaVault,
                    $VaultSettingsTable,
                    VaultSetting
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$VaultSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$MediaVault,
      $VaultSettingsTable,
      VaultSetting,
      $$VaultSettingsTableFilterComposer,
      $$VaultSettingsTableOrderingComposer,
      $$VaultSettingsTableAnnotationComposer,
      $$VaultSettingsTableCreateCompanionBuilder,
      $$VaultSettingsTableUpdateCompanionBuilder,
      (
        VaultSetting,
        BaseReferences<_$MediaVault, $VaultSettingsTable, VaultSetting>,
      ),
      VaultSetting,
      PrefetchHooks Function()
    >;

class $MediaVaultManager {
  final _$MediaVault _db;
  $MediaVaultManager(this._db);
  $$VaultAssetsTableTableManager get vaultAssets =>
      $$VaultAssetsTableTableManager(_db, _db.vaultAssets);
  $$VaultJobsTableTableManager get vaultJobs =>
      $$VaultJobsTableTableManager(_db, _db.vaultJobs);
  $$VaultSettingsTableTableManager get vaultSettings =>
      $$VaultSettingsTableTableManager(_db, _db.vaultSettings);
}
