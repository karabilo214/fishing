import 'package:fishtactix/features/trips/data/trip_places_repository.dart';
import 'package:fishtactix/features/trips/data/trip_preview_repository.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_forecast_view.dart';
import 'package:fishtactix/features/trips/presentation/trip_place_search_screen.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_form.dart';
import 'package:fishtactix/features/trips/presentation/trip_point_picker_screen.dart';
import 'package:fishtactix/features/trips/presentation/trip_route_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef TripMapPointPicker = Future<TripPlace?> Function(
  BuildContext context, {
  required String title,
  TripGeoPoint? initialPoint,
});

class TripPlanningScreen extends ConsumerStatefulWidget {
  const new({required this.draftId, this.onPickPoint, super.key});
  final String draftId;
  final TripMapPointPicker? onPickPoint;
  @override
  ConsumerState<TripPlanningScreen> createState() => _TripPlanningScreenState();
}

class _TripPlanningScreenState extends ConsumerState<TripPlanningScreen> {
  bool _refreshing = false;
  bool _resolvingPlace = false;
  Future<void> _refresh(TripDraft draft) async {
    setState(() => _refreshing = true);
    try {
      await ref.read(tripPreviewRepositoryProvider).refresh(draft);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).tripRefreshError),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<bool> _save(
    TripDraft draft,
    TripDraft? Function(TripDraft) change,
  ) async {
    if (ref.read(tripOwnerProvider) != draft.ownerId) {
      return false;
    }
    final saved = await ref.read(tripsRepositoryProvider).update(
      draft.ownerId,
      draft.id,
      (latest) {
        if (!mounted || ref.read(tripOwnerProvider) != draft.ownerId) {
          return null;
        }
        return change(latest)?.copyWith(updatedAt: DateTime.now().toUtc());
      },
    );
    if (!saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).tripSaveError)),
      );
    }
    return saved;
  }

  Future<void> _delete(TripDraft draft) async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.tripDeleteConfirm),
        content: Text(l.tripDeleteMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.tripDelete),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        ref.read(tripOwnerProvider) != draft.ownerId) {
      return;
    }
    try {
      await ref.read(tripsRepositoryProvider).delete(draft.ownerId, draft.id);
      if (mounted && ref.read(tripOwnerProvider) == draft.ownerId) {
        Navigator.of(context).pop();
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.tripDeleteError)));
      }
    }
  }

  Future<void> _place(TripDraft draft, bool origin) async {
    final l = AppLocalizations.of(context);
    final title = origin ? l.tripOrigin : l.tripDestination;
    final point = (origin ? draft.origin : draft.destination)?.point;
    final result = widget.onPickPoint == null
        ? await Navigator.of(context).push<TripPlace>(
            MaterialPageRoute(
              builder: (_) =>
                  TripPointPickerScreen(title: title, initialPoint: point),
            ),
          )
        : await widget.onPickPoint!(context, title: title, initialPoint: point);
    if (result != null && mounted) {
      await _resolvePlace(draft, result, origin);
    }
  }

  Future<void> _resolvePlace(
    TripDraft draft,
    TripPlace selected,
    bool origin,
  ) async {
    final language = AppLocalizations.of(context).localeName;
    final persisted = await _save(
      draft,
      (latest) => origin
          ? latest.copyWith(origin: selected)
          : latest.copyWith(destination: selected),
    );
    if (!persisted || !mounted || selected.timezoneId != null) return;
    setState(() => _resolvingPlace = true);
    TripPlace? resolved;
    try {
      resolved = await ref
          .read(tripPlacesRepositoryProvider)
          .resolveMapPoint(draft, selected.point, language);
    } on Object {
      // Retain the chosen point without inventing a source or time zone.
    }
    if (!mounted) return;
    setState(() => _resolvingPlace = false);
    if (resolved != null) {
      final place = resolved;
      await _save(draft, (latest) {
        final current = origin ? latest.origin : latest.destination;
        if (current?.point != selected.point) return null;
        return origin
            ? latest.copyWith(origin: place)
            : latest.copyWith(destination: place);
      });
    }
    if (mounted && resolved?.timezoneId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).tripResolveUnavailable),
        ),
      );
    }
  }

  Future<void> _search(TripDraft draft, bool origin) async {
    final l = AppLocalizations.of(context);
    final selected = await Navigator.of(context).push<TripPlace>(
      MaterialPageRoute(
        builder: (_) => TripPlaceSearchScreen(
          draft: draft,
          title: origin ? l.tripOrigin : l.tripDestination,
        ),
      ),
    );
    if (selected != null && mounted) {
      if (selected.timezoneId == null) {
        await _resolvePlace(draft, selected, origin);
      } else {
        await _save(
          draft,
          (latest) => origin
              ? latest.copyWith(origin: selected)
              : latest.copyWith(destination: selected),
        );
      }
    }
  }

  Future<void> _date(TripDraft draft) async {
    final now = DateTime.now();
    final value = await showDatePicker(
      context: context,
      initialDate:
          draft.departureDate?.calendarValue ??
          DateTime.utc(now.year, now.month, now.day),
      firstDate: DateTime.utc(1),
      lastDate: DateTime.utc(9999, 12, 31),
    );
    if (value != null && mounted) {
      await _save(
        draft,
        (latest) => latest.copyWith(
          departureDate: TripLocalDate(value.year, value.month, value.day),
        ),
      );
    }
  }

  Future<void> _stay(TripDraft draft) async {
    final range = draft.stayPeriod;
    final value = await showDateRangePicker(
      context: context,
      initialDateRange: range == null
          ? null
          : DateTimeRange(
              start: range.start.calendarValue,
              end: range.lastDate.calendarValue,
            ),
      firstDate: DateTime.utc(1),
      lastDate: DateTime.utc(9999, 12, 30),
    );
    if (value != null && mounted) {
      await _save(
        draft,
        (latest) => latest.copyWith(
          stayPeriod: TripLocalDateRange(
            start: TripLocalDate(
              value.start.year,
              value.start.month,
              value.start.day,
            ),
            endExclusive: TripLocalDate(
              value.end.year,
              value.end.month,
              value.end.day,
            ).addDays(1),
          ),
        ),
      );
    }
  }

  Future<void> _duration(TripDraft draft) async {
    final value = await showDialog<int>(
      context: context,
      builder: (_) =>
          _TripDurationDialog(seconds: draft.plannedTravelSeconds ?? 0),
    );
    if (value != null && mounted) {
      await _save(
        draft,
        (latest) => latest.copyWith(plannedTravelSeconds: value),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final owner = ref.watch(tripOwnerProvider);
    final draftState = owner == null
        ? null
        : ref.watch(tripDraftProvider((ownerId: owner, id: widget.draftId)));
    final loadedDraft = draftState?.asData?.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.tripTitle),
        actions: [
          if (loadedDraft != null)
            IconButton(
              tooltip: l.tripDelete,
              onPressed: () => _delete(loadedDraft),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: owner == null
          ? Center(child: Text(l.tripNotFound))
          : draftState!.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(child: Text(l.tripNotFound)),
              data: (draft) => draft == null
                  ? Center(child: Text(l.tripNotFound))
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: TripPlanningForm(
                        draft: draft,
                        onOpenRoute: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => TripRouteScreen(draftId: draft.id),
                          ),
                        ),
                        resolvingPlace: _resolvingPlace,
                        onSearchOrigin: () => _search(draft, true),
                        onSearchDestination: () => _search(draft, false),
                        onRetryOriginTimezone: draft.origin == null
                            ? null
                            : () => _resolvePlace(draft, draft.origin!, true),
                        onRetryDestinationTimezone: draft.destination == null
                            ? null
                            : () => _resolvePlace(
                                draft,
                                draft.destination!,
                                false,
                              ),
                        road: ref
                            .watch(tripPreviewProvider(draft))
                            .asData
                            ?.value
                            ?.road,
                        arrival: ref
                            .watch(tripPreviewProvider(draft))
                            .asData
                            ?.value
                            ?.arrival,
                        forecast: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton(
                              onPressed: _refreshing
                                  ? null
                                  : () => _refresh(draft),
                              child: Text(l.tripRefreshFacts),
                            ),
                            if (_refreshing) const LinearProgressIndicator(),
                            TripForecastView(
                              preview: ref
                                  .watch(tripPreviewProvider(draft))
                                  .asData
                                  ?.value,
                            ),
                          ],
                        ),
                        onChooseOriginOnMap: () => _place(draft, true),
                        onChooseDestinationOnMap: () => _place(draft, false),
                        onChooseDepartureDate: () => _date(draft),
                        onChooseStayPeriod: () => _stay(draft),
                        onChooseTravelDuration: () => _duration(draft),
                        onClearTravelDuration: () => _save(
                          draft,
                          (latest) => latest.copyWith(clearPlannedTravel: true),
                        ),
                      ),
                    ),
            ),
    );
  }
}

class _TripDurationDialog extends StatefulWidget {
  const new({required this.seconds});
  final int seconds;
  @override
  State<_TripDurationDialog> createState() => _TripDurationDialogState();
}

class _TripDurationDialogState extends State<_TripDurationDialog> {
  final form = GlobalKey<FormState>();
  late final List<TextEditingController> controls = [
    for (final v in [
      widget.seconds ~/ 86400,
      widget.seconds ~/ 3600 % 24,
      widget.seconds ~/ 60 % 60,
      widget.seconds % 60,
    ])
      TextEditingController(text: '$v'),
  ];
  @override
  void dispose() {
    for (final control in controls) {
      control.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.tripPlannedDuration),
      content: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: controls[i],
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: [
                        l.tripDurationDays,
                        l.tripDurationHours,
                        l.tripDurationMinutes,
                        l.tripDurationSeconds,
                      ][i],
                    ),
                    validator: (text) {
                      final n = int.tryParse(text ?? '');
                      return n != null && n >= 0 ? null : l.tripInvalidDuration;
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              final values = controls.map((c) => int.parse(c.text)).toList();
              final total =
                  BigInt.from(values[0]) * BigInt.from(86400) +
                  BigInt.from(values[1]) * BigInt.from(3600) +
                  BigInt.from(values[2]) * BigInt.from(60) +
                  BigInt.from(values[3]);
              final seconds = int.tryParse(total.toString());
              if (seconds == null) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(l.tripInvalidDuration)));
                return;
              }
              Navigator.pop(context, seconds);
            }
          },
          child: Text(l.confirmButton),
        ),
      ],
    );
  }
}
