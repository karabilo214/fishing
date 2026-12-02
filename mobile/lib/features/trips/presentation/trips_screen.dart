import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class TripsScreen extends ConsumerWidget {
  const new({this.onPickPoint, super.key});
  final TripMapPointPicker? onPickPoint;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final owner = ref.watch(tripOwnerProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.tripTitle)),
      floatingActionButton: owner == null
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(l.tripCreate),
              onPressed: () async {
                final now = DateTime.now().toUtc();
                final draft = TripDraft(
                  id: const Uuid().v4(),
                  ownerId: owner,
                  createdAt: now,
                  updatedAt: now,
                );
                final saved = await ref
                    .read(tripsRepositoryProvider)
                    .save(draft);
                if (!context.mounted) return;
                if (saved) {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TripPlanningScreen(
                        draftId: draft.id,
                        onPickPoint: onPickPoint,
                      ),
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(l.tripSaveError)));
                }
              },
            ),
      body: owner == null
          ? Center(child: Text(l.tripNotFound))
          : ref
                .watch(tripDraftsProvider(owner))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(child: Text(l.tripNotFound)),
                  data: (drafts) => drafts.isEmpty
                      ? Center(child: Text(l.tripEmpty))
                      : ListView(
                          children: [
                            for (final draft in drafts)
                              ListTile(
                                minTileHeight: 64,
                                title: Text(
                                  draft.destination?.label ??
                                      (draft.destination == null
                                          ? l.tripPlaceUnknown
                                          : l.tripMapPointSelected),
                                ),
                                subtitle: Text(
                                  draft.departureDate?.iso ?? l.tripUnknown,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => TripPlanningScreen(
                                      draftId: draft.id,
                                      onPickPoint: onPickPoint,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
    );
  }
}
