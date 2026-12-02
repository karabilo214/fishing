import 'package:fishtactix/features/trips/data/trip_places_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/presentation/trip_place_credits.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Search runs only on explicit submission; results are observed from SQLite.
class TripPlaceSearchScreen extends ConsumerStatefulWidget {
  const new({required this.draft, required this.title, super.key});
  final TripDraft draft;
  final String title;
  @override
  ConsumerState<TripPlaceSearchScreen> createState() => _TripPlaceSearchState();
}

class _TripPlaceSearchState extends ConsumerState<TripPlaceSearchScreen> {
  final _text = TextEditingController();
  String? _query;
  bool _loading = false;
  bool _failed = false;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final query = _text.text.trim();
    if (query.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    final language = AppLocalizations.of(context).localeName;
    setState(() {
      _query = query;
      _loading = true;
      _failed = false;
    });
    try {
      await ref
          .read(tripPlacesRepositoryProvider)
          .search(widget.draft, query, language);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final query = _query;
    final result = query == null
        ? null
        : ref
              .watch(
                tripPlaceSearchProvider((
                  draft: widget.draft,
                  query: query,
                  language: l.localeName,
                )),
              )
              .asData
              ?.value;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _text,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(labelText: l.tripSearchPlaces),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _loading ? null : _submit,
            icon: const Icon(Icons.search),
            label: Text(l.tripSearchSubmit),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_failed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(l.tripSearchUnavailable),
            ),
          if (query == null) Text(l.tripSearchPrompt),
          if (query != null && !_loading && !_failed && result == null)
            Text(l.tripSearchUnavailable),
          if (result != null)
            Text(
              l.tripForecastCollected(
                result.fetchedAt.toUtc().toIso8601String(),
              ),
            ),
          if (query != null &&
              !_loading &&
              !_failed &&
              result != null &&
              result.places.isEmpty)
            Text(l.tripSearchNoResults),
          if (result != null)
            for (final place in result.places) ...[
              ListTile(
                minTileHeight: 64,
                title: Text(place.label ?? l.tripMapPointSelected),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (place.labelKind == 'nearby_address')
                      Text(l.tripNearbyAddressNotice),
                    Text(
                      place.timezoneId == null
                          ? l.tripTimezoneUnknown
                          : l.tripTimezone(place.timezoneId!),
                    ),
                  ],
                ),
                onTap: () => Navigator.of(context).pop(place),
              ),
              TripPlaceCredits(place: place),
            ],
        ],
      ),
    );
  }
}
