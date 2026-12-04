import 'dart:async';

import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/presentation/catch_detail_editor.dart';
import 'package:fishtactix/features/catches/presentation/catch_local_thumbnail.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class FishingEventsPanel extends ConsumerStatefulWidget {
  const new({required this.session, this.compact = false, super.key});
  final FishingSession session;
  final bool compact;
  @override
  ConsumerState<FishingEventsPanel> createState() => _FishingEventsState();
}

class _FishingEventsState extends ConsumerState<FishingEventsPanel> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  bool busy = false;
  int visibleMarks = 20;
  FishingSessionRepository? repository;
  final pendingFixes = <String, FishingSessionEvent>{};
  @override
  void dispose() {
    for (final event in pendingFixes.values) {
      repository?.cancelPointFix(event.ownerId, event.sessionId, event.id);
    }
    super.dispose();
  }

  FishingSessionKey get scope =>
      (owner: widget.session.ownerId, id: widget.session.id);
  bool get current =>
      mounted &&
      ref.read(fishingOwnerProvider) == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
  void notice(String message) {
    if (!mounted || !current) return;
    showNotice(SnackBar(content: Text(message)));
  }

  void clearNotice() {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar();
  }

  void showNotice(SnackBar bar) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar()
      ..showSnackBar(bar);
  }

  Future<void> mark(FishingEventType type) async {
    if (busy || !current || widget.session.status != 'active') return;
    final l = AppLocalizations.of(context);
    final owner = widget.session.ownerId;
    final id = widget.session.id;
    final eventId = const Uuid().v4();
    setState(() => busy = true);
    try {
      final repo = ref.read(fishingSessionRepositoryProvider);
      repository = repo;
      final event = await switch (type) {
        FishingEventType.bite => repo.recordBite(owner, id, eventId: eventId),
        FishingEventType.baitChange => repo.recordBaitChange(
          owner,
          id,
          eventId: eventId,
        ),
        FishingEventType.catchMark => repo.recordCatch(
          owner,
          id,
          eventId: eventId,
        ),
        FishingEventType.pointChange => repo.changePoint(
          owner,
          id,
          eventId: eventId,
          point: null,
        ),
      };
      if (!mounted || !current) return;
      if (event == null) {
        notice(l.fishingSaveFailed);
        return;
      }
      showNotice(
        SnackBar(
          content: Text(l.fishingEventSaved),
          persist: false,
          action: SnackBarAction(
            label: l.fishingEventUndo,
            onPressed: () => unawaited(cancel(event.id)),
          ),
        ),
      );
      if (type == FishingEventType.pointChange) unawaited(tryPointFix(event));
      if (type == FishingEventType.catchMark) await offerPhoto(event.id);
    } on Object {
      notice(l.fishingSaveFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editCatch({String? eventId, bool capture = false}) async {
    if (!current) return;
    clearNotice();
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CatchDetailEditor(
          owner: widget.session.ownerId,
          sessionId: widget.session.id,
          eventId: eventId,
          captureOnOpen: capture,
        ),
      ),
    );
  }

  Future<void> offerPhoto(String eventId) async {
    clearNotice();
    final l = AppLocalizations.of(context);
    final camera = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.fishingCatchPhotoOffer),
              FilledButton(
                key: const ValueKey('catch-offer-camera'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(l.fishingCatchCamera),
              ),
              TextButton(
                key: const ValueKey('catch-offer-skip'),
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.fishingCatchSkipPhoto),
              ),
            ],
          ),
        ),
      ),
    );
    if (current && camera == true) {
      await editCatch(eventId: eventId, capture: true);
    }
  }

  Future<void> tryPointFix(FishingSessionEvent event) async {
    final repo = repository;
    if (repo == null) return;
    pendingFixes[event.id] = event;
    try {
      if (!current) return;
      final service = ref.read(locationServiceProvider);
      final permission = await service.access();
      if (!current || permission != LocationAccess.granted) return;
      final point = await service.current();
      if (!current || point == null) return;
      await repo.attachPointFix(
        event.ownerId,
        event.sessionId,
        event.id,
        baseVersion: event.version,
        point: point,
        receivedAt: repo.clock().toUtc(),
      );
    } on Object {
      /* The durable mark keeps its unknown coordinates. */
    } finally {
      pendingFixes.remove(event.id);
      repo.cancelPointFix(event.ownerId, event.sessionId, event.id);
    }
  }

  Future<void> complete() async {
    if (busy || !current || widget.session.status != 'active') return;
    final l = AppLocalizations.of(context);
    setState(() => busy = true);
    clearNotice();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(l.fishingCompleteTitle),
          content: Text(l.fishingCompleteBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(l.tackleCancel),
            ),
            TextButton(
              key: const ValueKey('fishing-complete-confirm'),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(l.fishingFinishShort),
            ),
          ],
        ),
      );
      if (confirmed != true || !current) return;
      final result = await ref
          .read(fishingSessionRepositoryProvider)
          .complete(scope.owner, scope.id);
      if (current) {
        notice(result == null ? l.fishingSaveFailed : l.fishingCompleted);
      }
    } on Object {
      if (current) notice(l.fishingSaveFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cancel(String eventId) async {
    if (busy || !current || widget.session.status != 'active') return;
    final l = AppLocalizations.of(context);
    setState(() => busy = true);
    try {
      final repo = ref.read(fishingSessionRepositoryProvider);
      final activity = await repo.watchActivity(scope.owner, scope.id).first;
      if (!current) return;
      final event = activity?.events.where((e) => e.id == eventId).firstOrNull;
      if (event == null) return;
      if (event.deleted) {
        notice(l.fishingEventCancelled);
        return;
      }
      final saved = await repo.cancelEvent(
        scope.owner,
        scope.id,
        eventId,
        baseVersion: event.version,
      );
      if (current) {
        notice(saved ? l.fishingEventCancelled : l.fishingEventUndoFailed);
      }
    } on Object {
      notice(l.fishingEventUndoFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.watch(mediaOwnerContextProvider);
    if (!current) return const SizedBox.shrink();
    final saved = ref.watch(fishingSessionActivityProvider(scope));
    final activity = saved.value;
    final events = [...?activity?.events]
      ..sort((a, b) => b.localOrdinal.compareTo(a.localOrdinal));
    final canMark = widget.session.status == 'active';
    final count = NumberFormat.decimalPattern(l.localeName);
    if (widget.compact) {
      if (!canMark) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          FilledButton.icon(
            key: const ValueKey('fishing-event-catch'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(72),
              textStyle: Theme.of(context).textTheme.titleLarge,
            ),
            onPressed: busy ? null : () => mark(FishingEventType.catchMark),
            icon: const Icon(Icons.phishing, size: 28),
            label: Text(l.fishingEventCatch),
          ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.waves),
                    key: const ValueKey('fishing-event-bite'),
                    onPressed: busy ? null : () => mark(FishingEventType.bite),
                    label: Text(
                      l.fishingEventBite,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.sync_alt),
                    key: const ValueKey('fishing-event-bait'),
                    onPressed: busy
                        ? null
                        : () => mark(FishingEventType.baitChange),
                    label: Text(
                      l.fishingEventBait,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('fishing-complete'),
              onPressed: busy ? null : complete,
              icon: const Icon(Icons.flag_outlined),
              label: Text(l.fishingFinishShort),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canMark) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.waves),
                    key: const ValueKey('fishing-event-bite'),
                    onPressed: busy ? null : () => mark(FishingEventType.bite),
                    label: Text(
                      l.fishingEventBite,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.sync_alt),
                    key: const ValueKey('fishing-event-bait'),
                    onPressed: busy
                        ? null
                        : () => mark(FishingEventType.baitChange),
                    label: Text(
                      l.fishingEventBait,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.phishing),
            key: const ValueKey('fishing-event-catch'),
            onPressed: busy ? null : () => mark(FishingEventType.catchMark),
            label: Text(l.fishingEventCatch, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.place_outlined),
                    key: const ValueKey('fishing-event-move'),
                    onPressed: busy
                        ? null
                        : () => mark(FishingEventType.pointChange),
                    label: Text(
                      l.fishingEventMove,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('fishing-catch-add'),
                    onPressed: busy ? null : editCatch,
                    child: Text(l.fishingCatchAdd, textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ),
        ] else
          OutlinedButton(
            key: const ValueKey('fishing-catch-add'),
            onPressed: busy ? null : editCatch,
            child: Text(l.fishingCatchAdd),
          ),
        const SizedBox(height: 12),
        if (canMark) ...[
          ExplanationLabel(
            label: l.fishingEventBiteMarks(
              activity == null ? l.noData : count.format(activity.biteMarks),
            ),
            message: l.fishingEventCountNotice,
            buttonKey: const ValueKey('fishing-event-count-help'),
          ),
          AvailableText(
            l.fishingEventCatchMarks(
              activity == null ? l.noData : count.format(activity.catchMarks),
            ),
          ),

          if (activity != null) ...[
            ExplanationLabel(
              label: l.fishingEventCurrentPlace,
              message: l.fishingEventMoveNotice,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (activity.currentPlace.source == 'initial_context')
              Text(widget.session.input.placeName ?? l.fishingPlaceUnknown),
            Text(pointLabel(activity.currentPlace, l)),
          ],
        ],
        ExpansionTile(
          key: const ValueKey('fishing-event-journal'),
          title: Text(l.fishingEventJournal),
          children: [
            if (saved.hasError) Text(l.fishingSaveFailed),
            if (activity != null && events.isEmpty)
              Text(l.fishingEventNoEvents),
            for (final event in events.take(visibleMarks))
              ListTile(
                key: ValueKey('fishing-event-row-${event.id}'),
                leading: event.type == FishingEventType.catchMark
                    ? _CatchJournalPhoto(
                        owner: widget.session.ownerId,
                        sessionId: widget.session.id,
                        eventId: event.id,
                      )
                    : null,
                onTap:
                    event.type == FishingEventType.catchMark &&
                        !event.deleted &&
                        !busy
                    ? () => editCatch(eventId: event.id)
                    : null,
                title: Text(
                  eventLabel(event.type, l),
                  style: TextStyle(
                    decoration: event.deleted
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(eventDate(event.occurredAt, l)),
                    Text(pointLabel(event.place, l)),
                    if (event.pointReceivedAt case final DateTime time)
                      Text(l.fishingEventPointReceived(eventDate(time, l))),
                    if (event.deleted) Text(l.fishingEventCancelled),
                    if (event.type == FishingEventType.baitChange)
                      Text(l.fishingEventBaitNotice),
                  ],
                ),
                trailing: canMark && !event.deleted
                    ? IconButton(
                        tooltip: l.fishingEventUndo,
                        onPressed: busy ? null : () => cancel(event.id),
                        icon: const Icon(Icons.undo),
                      )
                    : null,
              ),
            if (events.length > visibleMarks)
              TextButton(
                onPressed: () => setState(() => visibleMarks += 20),
                child: Text(l.fishingEventMore),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

String pointLabel(FishingEventPlace place, AppLocalizations l) {
  final point = place.point;
  return point == null
      ? l.fishingEventUnknownPoint
      : l.fishingEventPoint(
          point.latitude.toStringAsFixed(2),
          point.longitude.toStringAsFixed(2),
        );
}

String eventLabel(FishingEventType type, AppLocalizations l) => switch (type) {
  FishingEventType.bite => l.fishingEventBite,
  FishingEventType.baitChange => l.fishingEventBait,
  FishingEventType.catchMark => l.fishingEventCatch,
  FishingEventType.pointChange => l.fishingEventMove,
};
String eventDate(DateTime date, AppLocalizations l) {
  final value = DateFormat.yMd(l.localeName).add_Hms().format(date.toUtc());
  return '$value UTC';
}

class _CatchJournalPhoto extends ConsumerWidget {
  const new({
    required this.owner,
    required this.sessionId,
    required this.eventId,
  });
  final String owner;
  final String sessionId;
  final String eventId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref
        .watch(catchDetailsProvider((owner: owner, eventId: eventId)))
        .value;
    if (detail == null ||
        detail.deleted ||
        detail.sessionId != sessionId ||
        detail.input.photoIds.isEmpty) {
      return const SizedBox.shrink();
    }
    return CatchLocalThumbnail(
      owner: owner,
      photoIds: detail.input.photoIds,
      bindings: detail.photoBindings,
    );
  }
}
