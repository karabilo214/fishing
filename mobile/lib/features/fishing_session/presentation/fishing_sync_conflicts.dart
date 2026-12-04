import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/catches/presentation/catch_ai_picker.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_resolution.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_format.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

// Both owner and epoch are part of the subscription identity.
typedef FishingConflictKey = ({String owner, int epoch});
// Explicit public family arguments specify the result and scope.
// ignore: specify_nonobvious_property_types
final fishingSyncConflictsProvider = StreamProvider.autoDispose
    .family<List<FishingSyncRecordRow>, FishingConflictKey>((ref, key) {
      final db = ref.watch(appDatabaseProvider);
      final failed = db.selectOnly(db.outbox)
        ..addColumns([db.outbox.opId])
        ..where(db.outbox.status.equalsValue(OutboxStatus.failed));
      return (db.select(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(key.owner) &
                (r.conflict.isNotNull() |
                    r.failureHistory.equals('[]').not() |
                    r.opId.isInQuery(failed)),
          ))
          .watch()
          .map((rows) {
            if (!ref.mounted) return <FishingSyncRecordRow>[];
            final current = ref.read(mediaOwnerContextProvider);
            return current.ownerId == key.owner &&
                    current.sessionEpoch == key.epoch
                ? rows
                      .where(
                        (row) =>
                            row.conflict != null ||
                            row.opId != null ||
                            (jsonDecode(row.failureHistory) as List).any(
                              (entry) =>
                                  entry is Map &&
                                  (entry['code'] == 'first_server_completion' ||
                                      (entry['data'] != null &&
                                          entry['op_id'] != null)),
                            ),
                      )
                      .toList()
                : <FishingSyncRecordRow>[];
          });
    });

bool _hasFishingSyncIssue(FishingSyncRecordRow row) =>
    row.conflict != null || row.dirty;
String _fishingSyncBody(List<FishingSyncRecordRow> rows, AppLocalizations l) {
  if (rows.any((row) => row.conflict != null)) return l.fishingSyncConflictBody;
  if (rows.any(_hasFishingSyncIssue)) return l.fishingSyncNotDelivered;
  final reconciled = rows.any(
    (row) => (jsonDecode(row.failureHistory) as List).any(
      (entry) => entry is Map && entry['code'] == 'first_server_completion',
    ),
  );
  return reconciled
      ? l.fishingSyncCompletionResolved
      : l.fishingSyncHistoryPreserved;
}

class FishingSyncConflictNotice extends ConsumerWidget {
  const new({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaOwnerContextProvider);
    final owner = access.ownerId;
    if (owner == null || owner == 'guest') return const SizedBox.shrink();
    final rows = ref
        .watch(
          fishingSyncConflictsProvider((
            owner: owner,
            epoch: access.sessionEpoch,
          )),
        )
        .value;
    if (rows == null || rows.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final hasIssue = rows.any(_hasFishingSyncIssue);
    return Card(
      child: ListTile(
        key: const ValueKey('fishing-sync-conflict-notice'),
        leading: Icon(hasIssue ? Icons.sync_problem : Icons.info_outline),
        title: Text(
          rows.any((row) => row.conflict != null)
              ? l.fishingSyncConflictTitle
              : l.fishingSyncHistoryTitle,
        ),
        subtitle: Text(_fishingSyncBody(rows, l)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.fishingConflicts),
      ),
    );
  }
}

class FishingSyncConflictsScreen extends ConsumerStatefulWidget {
  const new({super.key});
  @override
  ConsumerState<FishingSyncConflictsScreen> createState() => _ConflictsState();
}

class _ConflictsState extends ConsumerState<FishingSyncConflictsScreen> {
  bool busy = false;
  bool failed = false;
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  bool get current {
    if (!mounted) return false;
    final now = ref.read(mediaOwnerContextProvider);
    return mounted &&
        now.ownerId == access.ownerId &&
        now.sessionEpoch == access.sessionEpoch;
  }

  Future<void> resolve(
    Future<void> Function(FishingSyncResolution) action,
  ) async {
    if (!current || busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await action(
        FishingSyncResolution(
          ref.read(appDatabaseProvider),
          ref.read(apiClientProvider),
          isCurrent: () => current,
        ),
      );
      if (!current) return;
      final state = ref.read(sessionControllerProvider);
      if (state is ConfirmFishingSession) {
        await ref
            .read(sessionControllerProvider.notifier)
            .fishingSessionChosen();
        if (mounted &&
            current &&
            ref.read(sessionControllerProvider) is SignedIn) {
          context.go(AppRoutes.home);
        }
      } else {
        ref.read(syncCoordinatorProvider).requestSync();
      }
    } on FishingActiveSelectionChanged {
      if (current) {
        if (ref.read(sessionControllerProvider) is ConfirmFishingSession) {
          await ref
              .read(sessionControllerProvider.notifier)
              .fishingSessionChosen();
        } else {
          ref.read(syncCoordinatorProvider).requestSync();
        }
        if (current) setState(() => failed = true);
      }
    } on Object {
      if (current) setState(() => failed = true);
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaOwnerContextProvider);
    final l = AppLocalizations.of(context);
    if (!current || access.ownerId == null) return const SizedBox.shrink();
    final rows = ref.watch(
      fishingSyncConflictsProvider((
        owner: access.ownerId!,
        epoch: access.sessionEpoch,
      )),
    );
    final pending =
        ref.watch(sessionControllerProvider) is ConfirmFishingSession;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.fishingSyncHistoryTitle),
        automaticallyImplyLeading: !pending,
      ),
      body: rows.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(l.errorUnknown)),
        data: (records) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(_fishingSyncBody(records, l)),
            if (failed)
              Text(
                l.fishingSyncChoiceFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (busy) const LinearProgressIndicator(),
            for (final row in records)
              _ConflictCard(
                key: ValueKey('${row.entity}:${row.recordId}:${row.conflict}'),
                row: row,
                busy: busy,
                onActive: (id) =>
                    resolve((service) => service.chooseActive(row, id)),
                onFields: (choices) =>
                    resolve((service) => service.chooseFields(row, choices)),
              ),
            if (records.isEmpty) Text(l.fishingSyncNoConflicts),
            if (pending)
              TextButton(
                onPressed: busy
                    ? null
                    : () => ref
                          .read(sessionControllerProvider.notifier)
                          .signOut(),
                child: Text(l.signOut),
              ),
          ],
        ),
      ),
    );
  }
}

class _ConflictCard extends ConsumerStatefulWidget {
  const new({
    required this.row,
    required this.busy,
    required this.onActive,
    required this.onFields,
    super.key,
  });
  final FishingSyncRecordRow row;
  final bool busy;
  final void Function(String id) onActive;
  final void Function(Map<String, bool>) onFields;
  @override
  ConsumerState<_ConflictCard> createState() => _ConflictCardState();
}

class _ConflictCardState extends ConsumerState<_ConflictCard> {
  final choices = <String, bool>{};
  String speciesName(Object? value, AppLocalizations l) => value is Map
      ? value['scientific_name']! as String
      : l.fishingCatchUnknown;
  String individual(Map<dynamic, dynamic> value, MeasurementFormatter format) {
    final length = format.length(
      (value['actual_length_m'] as num?)?.toDouble(),
    );
    final weight = format.weight(
      (value['actual_weight_kg'] as num?)?.toDouble(),
    );
    return '$length; $weight';
  }

  String label(String field, AppLocalizations l) =>
      switch (field.split('.').last) {
        'quantity' => l.fishingCatchQuantity,
        'species' => l.fishingCatchSpecies,
        'outcomes' ||
        'retained' ||
        'released' ||
        'unknown' => l.fishingCatchOutcomes,
        'group_total_weight_kg' => l.fishingCatchGroupWeight,
        'individuals' => l.fishingCatchActual,
        'notes' => l.fishingCatchNotes,
        'photo_ids' || 'photo_bindings' => l.fishingCatchPhotos,
        'deleted' => l.fishingSyncDeletionChoice,
        _ => l.fishingSyncRecordChoice,
      };
  Widget preview(String path, Map<String, Object?> wire, AppLocalizations l) {
    final detail = wire['catch_details'];
    final data = detail is Map<String, Object?> ? detail : <String, Object?>{};
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    Object? value = data;
    for (final part in path.split('.')) {
      value = value is Map<String, Object?> ? value[part] : null;
    }
    if (path == 'deleted' ||
        path == 'record' ||
        path == 'catch_details' ||
        path == 'incompatible_fields') {
      final event = wire['event'];
      final session = wire['session'];
      final photo = wire['photo'];
      if (session is Map<String, Object?>) {
        final input = fishingObject(session['input']);
        final end = session['ended_at'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(input['place_name'] as String? ?? l.fishingPlaceTitle),
            Text(
              fishingDate(DateTime.parse(session['started_at']! as String), l),
            ),
            Text(
              end is String
                  ? fishingDate(DateTime.parse(end), l)
                  : l.fishingActive,
            ),
            if (wire['completion_evidence'] != null)
              Text(l.fishingAutoCompleted),
          ],
        );
      }
      if (photo is Map<String, Object?>) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.fishingCatchPhotos),
            Text(fishingDate(DateTime.parse(photo['linked_at']! as String), l)),
            if (photo['deleted'] == true) Text(l.fishingSyncDeletionChoice),
          ],
        );
      }
      if (event is Map<String, Object?> && data.isEmpty) {
        final value = FishingSessionEvent.fromJson(event);
        final point = value.place.point;
        final title = switch (value.type) {
          FishingEventType.bite => l.fishingEventBite,
          FishingEventType.catchMark => l.fishingEventCatch,
          FishingEventType.baitChange => l.fishingEventBait,
          FishingEventType.pointChange => l.fishingEventMove,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            Text(fishingDate(value.occurredAt, l)),
            if (value.deleted) Text(l.fishingSyncDeletionChoice),
            Text(
              point == null
                  ? l.fishingEventUnknownPoint
                  : l.fishingEventPoint(
                      point.latitude.toStringAsFixed(2),
                      point.longitude.toStringAsFixed(2),
                    ),
            ),
          ],
        );
      }
      final deleted = event is Map<String, Object?> && event['deleted'] == true;
      final input = data['input'];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (deleted) Text(l.fishingCatchDelete),
          if (input is Map<String, Object?>) ...[
            Text(
              '${l.fishingCatchSpecies}: '
              '${speciesName(input['species'], l)}',
            ),
            Text(
              '${l.fishingCatchQuantity}: '
              '${input['quantity'] ?? l.fishingCatchUnknown}',
            ),
            Text(
              '${l.fishingCatchNotes}: '
              '${input['notes'] ?? l.fishingCatchUnknown}',
            ),
          ],
        ],
      );
    }
    if (path == 'ai_snapshot' && value is Map<String, Object?>) {
      return CatchAiEstimates(snapshot: CatchAiSnapshot(value));
    }
    final field = path.split('.').last;
    if (field == 'group_total_weight_kg') {
      return AvailableText(format.weight((value as num?)?.toDouble()));
    }
    if (field == 'caught_at') {
      return Text(
        value is String
            ? fishingDate(DateTime.parse(value), l)
            : l.fishingCatchUnknown,
      );
    }
    if (field == 'species') {
      return Text(
        value is Map
            ? value['scientific_name']! as String
            : l.fishingCatchUnknown,
      );
    }
    if (field == 'outcomes' && value is Map) {
      return Text(
        '${l.fishingCatchRetained}: ${value['retained']}; '
        '${l.fishingCatchReleased}: ${value['released']}; '
        '${l.fishingCatchUnknownOutcome}: ${value['unknown']}',
      );
    }
    if (field == 'individuals' && value is List) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${l.fishingCatchActual}: ${value.length}'),
          for (final row in value)
            if (row is Map) Text(individual(row, format)),
        ],
      );
    }
    if (field == 'tackle_snapshots' && value is List) {
      return Text(
        value
            .map((row) => row is Map ? row['name'] : null)
            .whereType<String>()
            .join(', '),
      );
    }
    if (value is List) return Text('${label(path, l)}: ${value.length}');
    return Text(
      value is String || value is num ? '$value' : l.fishingCatchUnknown,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (widget.row.conflict == null) {
      final history = (jsonDecode(widget.row.failureHistory) as List)
          .cast<Map<String, Object?>>();
      final completions = history.where(
        (entry) => entry['code'] == 'first_server_completion',
      );
      final db = ref.watch(appDatabaseProvider);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (completions.isNotEmpty) ...[
                Text(l.fishingSyncFirstCompletion),
                Text(l.fishingSyncLocal),
                preview('record', fishingObject(completions.last['local']), l),
                Text(l.fishingSyncCloud),
                preview('record', fishingObject(completions.last['remote']), l),
              ],
              if (completions.isNotEmpty)
                StreamBuilder<List<FishingSyncRecordRow>>(
                  stream:
                      (db.select(db.fishingSyncRecords)..where(
                            (r) =>
                                r.ownerId.equals(widget.row.ownerId) &
                                r.entity.isNotValue(fishingSessionEntity) &
                                r.dirty.equals(true),
                          ))
                          .watch(),
                  builder: (context, snapshot) {
                    final children = (snapshot.data ?? <FishingSyncRecordRow>[])
                        .where((row) {
                          final wire = fishingObject(jsonDecode(row.payload));
                          return fishingObject(
                                wire[row.entity == fishingEventEntity
                                    ? 'event'
                                    : 'photo'],
                              )['session_id'] ==
                              widget.row.recordId;
                        });
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (children.isNotEmpty)
                          Text(l.fishingSyncNotDelivered),
                        for (final child in children)
                          preview(
                            'record',
                            fishingObject(jsonDecode(child.payload)),
                            l,
                          ),
                      ],
                    );
                  },
                ),
              if (completions.isEmpty)
                preview(
                  'record',
                  fishingObject(jsonDecode(widget.row.payload)),
                  l,
                ),
              StreamBuilder<OutboxData?>(
                stream:
                    (db.select(db.outbox)..where(
                          (r) =>
                              r.opId.equals(widget.row.opId ?? '') &
                              r.status.equalsValue(OutboxStatus.failed),
                        ))
                        .watchSingleOrNull(),
                builder: (context, snapshot) {
                  final code = snapshot.data?.lastError;
                  final savedCodes = history
                      .where(
                        (entry) =>
                            entry['data'] != null && entry['op_id'] != null,
                      )
                      .map((entry) => entry['code'])
                      .whereType<String>();
                  final codes = {...savedCodes, ?code}.where(
                    (code) => const {
                      'validation_failed',
                      'not_found',
                      'forbidden',
                      'rejected',
                      'session_delete_not_supported',
                      'media_checksum_mismatch',
                      'media_storage_quota_exceeded',
                    }.contains(code),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (snapshot.data != null)
                        Text(l.fishingSyncDeliveryFailed)
                      else if (savedCodes.isNotEmpty)
                        Text(l.fishingSyncHistoryPreserved),
                      for (final code in codes) Text(code),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
    }
    final conflict = fishingObject(jsonDecode(widget.row.conflict!));
    if (conflict['active_conflict'] == true) {
      final remote = fishingObject(conflict['active']);
      final local = fishingObject(
        fishingObject(jsonDecode(widget.row.payload))['session'],
      );
      final cloud = fishingObject(remote['session']);
      String started(Map<String, Object?> session) =>
          fishingDate(DateTime.parse(session['started_at']! as String), l);
      String title(Map<String, Object?> session) =>
          fishingObject(session['input'])['place_name'] as String? ??
          l.fishingPlaceTitle;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.fishingTransferTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(l.fishingTransferBody),
              FilledButton(
                onPressed: widget.busy
                    ? null
                    : () => widget.onActive(widget.row.recordId),
                child: Text(
                  '${l.fishingSyncLocal}: ${title(local)} — ${started(local)}',
                ),
              ),
              OutlinedButton(
                onPressed: widget.busy
                    ? null
                    : () => widget.onActive(remote['id']! as String),
                child: Text(
                  '${l.fishingSyncCloud}: ${title(cloud)} — ${started(cloud)}',
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (widget.row.entity == fishingSessionEntity) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.fishingSyncCompletionConflict),
              Text(l.fishingSyncLocal),
              preview('record', fishingObject(conflict['local']), l),
              Text(l.fishingSyncCloud),
              preview('record', fishingObject(conflict['remote']), l),
            ],
          ),
        ),
      );
    }
    final fields = (conflict['fields']! as List).cast<String>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.fishingSyncRecordChoice,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final field in fields) ...[
              Text(
                label(field, l),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(l.fishingSyncLocal),
              preview(field, fishingObject(conflict['local']), l),
              Text(l.fishingSyncCloud),
              preview(field, fishingObject(conflict['remote']), l),
              DropdownButtonFormField<bool>(
                key: ValueKey('fishing-conflict-$field'),
                initialValue: choices[field],
                decoration: InputDecoration(labelText: label(field, l)),
                isExpanded: true,
                items: [
                  DropdownMenuItem(
                    value: true,
                    child: Text(l.fishingSyncLocal),
                  ),
                  DropdownMenuItem(
                    value: false,
                    child: Text(l.fishingSyncCloud),
                  ),
                ],
                onChanged: widget.busy
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => choices[field] = value);
                        }
                      },
              ),
              const SizedBox(height: 16),
            ],
            FilledButton(
              onPressed:
                  widget.busy ||
                      fields.any((field) => !choices.containsKey(field))
                  ? null
                  : () => widget.onFields({...choices}),
              child: Text(l.fishingSyncSaveChoices),
            ),
          ],
        ),
      ),
    );
  }
}
