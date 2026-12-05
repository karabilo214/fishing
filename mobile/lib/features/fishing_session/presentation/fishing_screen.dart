import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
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
import 'package:fishtactix/features/species/domain/angling_species.dart';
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
  int historyPage = 0;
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

  Future<void> deleteSession(FishingSession session) async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l.fishingDelete),
        content: Text(l.fishingDeleteNotice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l.confirmButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !current || busy) return;
    setState(() => busy = true);
    try {
      final saved = await ref
          .read(fishingSessionRepositoryProvider)
          .deleteSession(session.ownerId, session.id);
      if (!current) return;
      if (!saved) {
        failed();
        return;
      }
      setState(() {
        if (selectedId == session.id) selectedId = null;
        historyPage = 0;
      });
    } on Object {
      if (current) failed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
        body: Center(child: AvailableText(l.noData)),
      );
    }
    final active = ref.watch(activeFishingSessionProvider(owner));
    final all = ref.watch(
      _historyPageProvider((owner: owner, page: historyPage)),
    );
    final selected = selectedId == null
        ? active
        : ref.watch(fishingSessionProvider((owner: owner, id: selectedId!)));
    final session = selected.value;
    final activeValue = active.value;
    final forecast = session == null
        ? null
        : ref
              .watch(
                fishingForecastContextProvider((owner: owner, id: session.id)),
              )
              .asData
              ?.value;
    final currentPlace = forecast?.input ?? session?.input;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.detailsMode ? l.navMore : l.navFishing),
      ),
      body: ListView(
        key: const ValueKey('fishing-list'),
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          if (activeValue != null && session?.id != activeValue.id)
            FilledButton.icon(
              icon: const Icon(Icons.phishing),
              onPressed: busy
                  ? null
                  : () => setState(() => selectedId = activeValue.id),
              label: Text(l.fishingResume),
            ),
          if (selected.isLoading)
            const Center(child: CircularProgressIndicator())
          else if (session != null) ...[
            Text(
              session.status == 'active' ? l.fishingActive : l.fishingCompleted,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (session.status == 'completed')
              FishingSummaryPanel(
                owner: session.ownerId,
                sessionId: session.id,
              ),
            FishingEventsPanel(key: ValueKey(session.id), session: session),
            ExplanationLabel(
              label: l.fishingPlace,
              message: [
                l.fishingLocalOnly,
                if (session.input.point != null ||
                    session.input.section != null)
                  l.fishingApproximatePoint,
              ].join('\n\n'),
              buttonKey: const ValueKey('fishing-place-help'),
            ),
            Text(
              currentPlace?.placeName ?? '',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (currentPlace?.waterbodyId != null)
              Text(l.fishingWaterbodyLinked),
            Text(l.fishingStarted(fishingDate(session.startedAt, l))),
            if (session.endedAt != null)
              Text(l.fishingEnded(fishingDate(session.endedAt!, l))),
            if (session.input.point == null && session.input.section == null)
              Text(l.fishingCoordinatesUnknown),
            if (session.input.targetSpecies
                case final SpeciesSelection selection) ...[
              Text(l.fishingTarget),
              FishingTargetLabel(selection: selection),
            ],
            if (ProfileLabels.methods(l)[session.input.method]
                case final String method) ...[
              Text(l.fishingMethod),
              Text(method),
            ],
            if (session.status == 'active')
              FilledButton.icon(
                icon: const Icon(Icons.stop_circle_outlined),
                key: const ValueKey('fishing-complete'),
                onPressed: busy ? null : () => complete(session),
                label: Text(l.fishingComplete),
              )
            else if (activeValue == null)
              FilledButton.icon(
                icon: const Icon(Icons.add),
                onPressed: busy ? null : newSession,
                label: Text(l.fishingNew),
              ),
            const SizedBox(height: 16),
            FishingSnapshotView(snapshot: session.initialSnapshot),
          ] else if (selectedId != null) ...[
            Text(l.fishingRecordUnavailable),
            OutlinedButton.icon(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => selectedId = null),
              label: Text(l.fishingBack),
            ),
          ] else ...[
            ExplanationLabel(
              label: l.fishingNew,
              message: l.fishingOfflineNotice,
              style: Theme.of(context).textTheme.headlineSmall,
              buttonKey: const ValueKey('fishing-start-help'),
            ),
            Form(
              key: form,
              child: TextFormField(
                key: const ValueKey('fishing-place'),
                controller: place,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: l.fishingPlace,
                  suffixIcon: ExplanationButton(
                    title: l.fishingPlace,
                    message: l.fishingLocalOnly,
                  ),
                ),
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
              ExplanationLabel(
                label: l.fishingPlace,
                message: l.fishingApproximatePoint,
              ),
            if (widget.initialInput?.waterbodyId == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.my_location),
                onPressed: busy ? null : location,
                label: Text(l.fishingUseLocation),
              ),
            if (point != null && widget.initialInput?.point == null)
              TextButton.icon(
                icon: const Icon(Icons.location_off_outlined),
                onPressed: busy ? null : () => setState(() => point = null),
                label: Text(l.fishingRemoveLocation),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.phishing),
              onPressed: busy
                  ? null
                  : () async {
                      final value = await Navigator.push<SpeciesSelection>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SpeciesScreen(
                            selectionMode: true,
                            water: widget.initialInput?.waterbodyId == null
                                ? null
                                : AnglingWater.freshwater,
                          ),
                        ),
                      );
                      if (current && value != null) {
                        setState(() => target = value);
                      }
                    },
              label: target == null
                  ? Text(l.fishingChooseTarget)
                  : FishingTargetLabel(selection: target!),
            ),
            if (target != null)
              TextButton.icon(
                icon: const Icon(Icons.clear),
                onPressed: busy ? null : () => setState(() => target = null),
                label: Text(l.fishingClearTarget),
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
            FilledButton.icon(
              icon: const Icon(Icons.phishing),
              key: const ValueKey('fishing-start'),
              onPressed: busy ? null : start,
              label: Text(l.fishingStart),
            ),
          ],
          if (activeValue != null)
            FishingAutoStatusPanel(owner: owner, sessionId: activeValue.id),
          const SizedBox(height: 24),
          Text(l.fishingHistory, style: Theme.of(context).textTheme.titleLarge),
          if (all.hasError)
            Text(l.fishingSaveFailed)
          else if (all.value?.isEmpty ?? false)
            Text(l.fishingNoHistory),
          for (final item in (all.value ?? const <FishingSession>[]).take(20))
            ListTile(
              title: Text(item.input.placeName ?? l.fishingPlaceUnknown),
              subtitle: Text(fishingHistoryLabel(item, l)),
              trailing: IconButton(
                key: ValueKey('fishing-delete-${item.id}'),
                tooltip: l.fishingDelete,
                onPressed: busy ? null : () => deleteSession(item),
                icon: const Icon(Icons.delete_outline),
              ),
              onTap: busy ? null : () => setState(() => selectedId = item.id),
            ),
          if (historyPage > 0 || (all.value?.length ?? 0) > 20)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .previousPageTooltip,
                  onPressed: historyPage == 0
                      ? null
                      : () => setState(() => historyPage--),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('${historyPage + 1}'),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                  onPressed: (all.value?.length ?? 0) <= 20
                      ? null
                      : () => setState(() => historyPage++),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// A bounded database page keeps long saved-session histories inexpensive.
// ignore: specify_nonobvious_property_types
final _historyPageProvider = StreamProvider.autoDispose
    .family<List<FishingSession>, ({String owner, int page})>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSessionRepositoryProvider)
          .watchAll(key.owner, limit: 21, offset: key.page * 20);
    });
