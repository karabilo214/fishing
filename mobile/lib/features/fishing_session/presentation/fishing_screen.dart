import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_status.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_events_panel.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_format.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_snapshot_view.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_summary_panel.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_target_label.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/profile/presentation/profile_labels.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingScreen extends ConsumerStatefulWidget {
  const new({
    this.initialInput,
    this.initialSessionId,
    this.detailsMode = false,
    super.key,
  });
  final FishingStartInput? initialInput;
  final String? initialSessionId;
  final bool detailsMode;
  @override
  ConsumerState<FishingScreen> createState() => _FishingScreenState();
}

class _FishingScreenState extends ConsumerState<FishingScreen> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  final form = GlobalKey<FormState>();
  final scroll = ScrollController();
  late final TextEditingController place = TextEditingController(
    text: widget.initialInput?.placeName ?? '',
  );
  late GridPoint? point = widget.initialInput?.point;
  late SpeciesSelection? target = widget.initialInput?.targetSpecies;
  late String? method = widget.initialInput?.method;
  late String? selectedId = widget.initialSessionId;
  bool busy = false;
  bool get current =>
      mounted &&
      ref.read(fishingOwnerProvider) == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
  @override
  void dispose() {
    place.dispose();
    scroll.dispose();
    super.dispose();
  }

  void failed() {
    if (current) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).fishingSaveFailed)),
      );
    }
  }

  Future<void> start() async {
    if (busy || !current) return;
    if (place.text.trim().isEmpty &&
        point == null &&
        widget.initialInput?.waterbodyId == null) {
      form.currentState?.validate();
      if (scroll.hasClients) scroll.jumpTo(0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).fishingPlaceRequired),
        ),
      );
      return;
    }
    final owner = ref.read(fishingOwnerProvider);
    if (owner == null) return;
    setState(() => busy = true);
    try {
      final original = widget.initialInput;
      final input = FishingStartInput(
        placeName: place.text.trim().isEmpty ? null : place.text.trim(),
        point: point,
        waterbodyId: original?.waterbodyId,
        section: original?.section,
        targetSpecies: target,
        method: method,
        timezone: original?.timezone,
        language: Localizations.localeOf(context).languageCode,
      );
      final result = await ref
          .read(fishingSessionRepositoryProvider)
          .startOrResume(owner, input);
      if (current) {
        if (result == null) {
          failed();
        } else {
          setState(() => selectedId = result.session.id);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (current && scroll.hasClients) scroll.jumpTo(0);
          });
        }
      }
    } on Object {
      failed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> location() async {
    if (busy || !current) return;
    setState(() => busy = true);
    final l = AppLocalizations.of(context);
    try {
      final service = ref.read(locationServiceProvider);
      var permission = await service.access();
      if (!current) return;
      if (permission == LocationAccess.denied) {
        permission = await service.request();
      }
      if (!current) return;
      final value = permission == LocationAccess.granted
          ? await service.current()
          : null;
      if (!current) return;
      if (value == null && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.fishingLocationUnavailable)));
      } else {
        setState(() => point = value);
      }
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.fishingLocationUnavailable)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> complete(FishingSession session) async {
    if (busy || !current) return;
    final l = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.fishingCompleteTitle),
        content: Text(l.fishingCompleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l.tackleCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(l.fishingComplete),
          ),
        ],
      ),
    );
    if (yes != true || !current) return;
    setState(() => busy = true);
    try {
      final result = await ref
          .read(fishingSessionRepositoryProvider)
          .complete(session.ownerId, session.id);
      if (current) {
        if (result == null) {
          failed();
        } else {
          setState(() => selectedId = result.id);
        }
      }
    } on Object {
      failed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void newSession() {
    setState(() {
      selectedId = null;
      place.text = widget.initialInput?.placeName ?? '';
      point = widget.initialInput?.point;
      target = widget.initialInput?.targetSpecies;
      method = widget.initialInput?.method;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.listen(fishingAutoUiProvider, (_, next) {
      final completed = next.value;
      if (!current ||
          completed?.phase != 'completed' ||
          completed?.owner != access.ownerId ||
          completed?.sessionId == null) {
        return;
      }
      setState(() => selectedId = completed!.sessionId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (current && scroll.hasClients) scroll.jumpTo(0);
      });
    });
    final owner = ref.watch(fishingOwnerProvider);
    ref.watch(mediaOwnerContextProvider);
    if (owner == null || !current) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.detailsMode ? l.navMore : l.navFishing),
        ),
        body: Center(child: Text(l.noData)),
      );
    }
    final active = ref.watch(activeFishingSessionProvider(owner));
    final all = ref.watch(fishingSessionsProvider(owner));
    final selected = selectedId == null
        ? active
        : ref.watch(fishingSessionProvider((owner: owner, id: selectedId!)));
    final session = selected.value;
    final activeValue = active.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.detailsMode ? l.navMore : l.navFishing),
      ),
      body: ListView(
        key: const ValueKey('fishing-list'),
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.detailsMode) ...[
            Text(l.fishingStageGridNotice),
            const SizedBox(height: 16),
          ],
          if (activeValue != null && session?.id != activeValue.id)
            FilledButton(
              onPressed: busy
                  ? null
                  : () => setState(() => selectedId = activeValue.id),
              child: Text(l.fishingResume),
            ),
          if (selected.isLoading)
            const Center(child: CircularProgressIndicator())
          else if (session != null) ...[
            Text(
              session.status == 'active' ? l.fishingActive : l.fishingCompleted,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (session.status == 'active')
              FishingAutoStatusPanel(
                owner: session.ownerId,
                sessionId: session.id,
              ),
            if (session.status == 'completed')
              FishingSummaryPanel(
                owner: session.ownerId,
                sessionId: session.id,
              ),
            FishingEventsPanel(key: ValueKey(session.id), session: session),
            Text(l.fishingEventInitialPlace),
            Text(
              session.input.placeName ?? l.fishingPlaceUnknown,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              session.input.waterbodyId == null
                  ? l.fishingWaterbodyUnknown
                  : l.fishingWaterbodyLinked,
            ),
            Text(l.fishingStarted(fishingDate(session.startedAt, l))),
            if (session.endedAt != null)
              Text(l.fishingEnded(fishingDate(session.endedAt!, l))),
            if (session.input.point == null && session.input.section == null)
              Text(l.fishingCoordinatesUnknown)
            else
              Text(l.fishingApproximatePoint),
            Text(l.fishingLocalOnly),
            Text(l.fishingTarget),
            if (session.input.targetSpecies
                case final SpeciesSelection selection)
              FishingTargetLabel(selection: selection)
            else
              Text(l.noData),
            Text(l.fishingMethod),
            Text(ProfileLabels.methods(l)[session.input.method] ?? l.noData),
            if (session.status == 'active')
              FilledButton(
                key: const ValueKey('fishing-complete'),
                onPressed: busy ? null : () => complete(session),
                child: Text(l.fishingComplete),
              )
            else if (activeValue == null)
              FilledButton(
                onPressed: busy ? null : newSession,
                child: Text(l.fishingNew),
              ),
            const SizedBox(height: 16),
            FishingSnapshotView(snapshot: session.initialSnapshot),
          ] else if (selectedId != null) ...[
            Text(l.fishingRecordUnavailable),
            OutlinedButton(
              onPressed: () => setState(() => selectedId = null),
              child: Text(l.fishingBack),
            ),
          ] else ...[
            Text(
              l.fishingNew,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(l.fishingOfflineNotice),
            Text(l.fishingLocalOnly),
            Form(
              key: form,
              child: TextFormField(
                key: const ValueKey('fishing-place'),
                controller: place,
                maxLength: 500,
                decoration: InputDecoration(labelText: l.fishingPlace),
                validator: (value) =>
                    value?.trim().isNotEmpty == true ||
                        point != null ||
                        widget.initialInput?.waterbodyId != null
                    ? null
                    : l.fishingPlaceRequired,
              ),
            ),
            if (widget.initialInput?.waterbodyId != null)
              Text(l.fishingWaterbodyLinked),
            if (point == null)
              Text(l.fishingCoordinatesUnknown)
            else
              Text(l.fishingApproximatePoint),
            if (widget.initialInput?.waterbodyId == null)
              OutlinedButton(
                onPressed: busy ? null : location,
                child: Text(l.fishingUseLocation),
              ),
            if (point != null && widget.initialInput?.point == null)
              TextButton(
                onPressed: busy ? null : () => setState(() => point = null),
                child: Text(l.fishingRemoveLocation),
              ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      final value = await Navigator.push<SpeciesSelection>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              const SpeciesScreen(selectionMode: true),
                        ),
                      );
                      if (current && value != null) {
                        setState(() => target = value);
                      }
                    },
              child: target == null
                  ? Text(l.fishingChooseTarget)
                  : FishingTargetLabel(selection: target!),
            ),
            if (target != null)
              TextButton(
                onPressed: busy ? null : () => setState(() => target = null),
                child: Text(l.fishingClearTarget),
              ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              key: ValueKey(method),
              initialValue: method,
              decoration: InputDecoration(labelText: l.fishingMethod),
              items: [
                DropdownMenuItem(child: Text(l.fishingOptional)),
                for (final entry in ProfileLabels.methods(l).entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: busy
                  ? null
                  : (value) => setState(() => method = value),
            ),
            FilledButton(
              key: const ValueKey('fishing-start'),
              onPressed: busy ? null : start,
              child: Text(l.fishingStart),
            ),
          ],
          const SizedBox(height: 24),
          Text(l.fishingHistory, style: Theme.of(context).textTheme.titleLarge),
          if (all.hasError)
            Text(l.fishingSaveFailed)
          else if (all.value?.isEmpty ?? false)
            Text(l.fishingNoHistory),
          for (final item in all.value ?? const <FishingSession>[])
            ListTile(
              title: Text(item.input.placeName ?? l.fishingPlaceUnknown),
              subtitle: Text(fishingHistoryLabel(item, l)),
              onTap: busy ? null : () => setState(() => selectedId = item.id),
            ),
        ],
      ),
    );
  }
}
