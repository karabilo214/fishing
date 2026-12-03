import 'dart:async';

import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/data/waterbody_rankings_repository.dart';
import 'package:fishtactix/features/recommendations/domain/waterbody_ranking.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class WaterbodyRankingDay extends ConsumerStatefulWidget {
  const new({
    required this.scope,
    required this.waterbodies,
    required this.compact,
    super.key,
  });
  final WaterbodyRankingScope scope;
  final List<SuggestedWaterbody> waterbodies;
  final bool compact;
  @override
  ConsumerState<WaterbodyRankingDay> createState() =>
      _WaterbodyRankingDayState();
}

class _WaterbodyRankingDayState extends ConsumerState<WaterbodyRankingDay> {
  late final AppLifecycleListener _lifecycle;
  Timer? _poll;
  Timer? _expiry;
  DateTime? _expiresAt;
  bool _foreground = true;
  bool _active = true;
  bool _paused = false;
  bool _busy = false;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        if (!_foreground) {
          _poll?.cancel();
          _poll = null;
        } else if (mounted) {
          _refresh();
        }
      },
    );
  }

  @override
  void didUpdateWidget(WaterbodyRankingDay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope != widget.scope) {
      _poll?.cancel();
      _poll = null;
      _paused = false;
      _expiresAt = null;
      _expiry?.cancel();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll?.cancel();
    _expiry?.cancel();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _paused = false);
    ref.invalidate(rankingRefreshProvider(widget.scope));
  }

  Future<void> _request() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _paused = false;
    });
    final scope = widget.scope;
    try {
      await ref.read(waterbodyRankingsRepositoryProvider).request(scope);
    } on AppFailure {
      // The durable request row carries a safe error code,
      // never raw response text.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _schedule(bool pending) {
    if (!pending || !_active || _paused) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    if (_polling) return;
    _poll ??= Timer(const Duration(seconds: 2), () async {
      _poll = null;
      if (!mounted || !_active) return;
      final scope = widget.scope;
      _polling = true;
      try {
        await ref.read(waterbodyRankingsRepositoryProvider).resume(scope);
      } on AppFailure {
        if (widget.scope == scope) _paused = true;
      } finally {
        _polling = false;
        if (mounted) setState(() {});
      }
    });
  }

  void _scheduleExpiry(DateTime? until, DateTime now) {
    final future = until != null && until.isAfter(now) ? until : null;
    if (_expiresAt == future) return;
    _expiry?.cancel();
    _expiresAt = future;
    if (future != null) {
      _expiry = Timer(future.difference(now), () {
        if (mounted) setState(() => _expiresAt = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    _active = _foreground && TickerMode.valuesOf(context).enabled;
    final saved = ref.watch(savedWaterbodyRankingProvider(widget.scope)).value;
    final answer = saved?.answer;
    final request = ref.watch(rankingRequestProvider(widget.scope)).value;
    final refresh = ref.watch(rankingRefreshProvider(widget.scope));
    final now = ref.read(recommendationClockProvider)().toUtc();
    final current = (saved?.isCurrent(now) ?? false) && !refresh.hasError;
    final pending =
        request != null && RecommendationsRepository.pending(request.phase);
    final retry =
        pending && (request.operationId == null || request.errorCode != null);
    _schedule(pending && request.operationId != null);
    _scheduleExpiry(answer?.effectiveUntil, now);
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l10n,
    );
    final names = {
      for (final waterbody in widget.waterbodies)
        waterbody.id:
            waterbody.localizedName(l10n.localeName) ??
            (waterbody.distanceM == null
                ? l10n.mapUnnamedWaterbody
                : '${l10n.mapUnnamedWaterbody} · '
                      '${format.distance(waterbody.distanceM)}'),
    };
    final status = answer == null
        ? l10n.recRankingEmpty
        : answer.effectiveUntil == null
        ? l10n.recUnknownValidity
        : current
        ? l10n.recFreshUntil(
            DateFormat.Hm(l10n.localeName)
                .format(answer.effectiveUntil!.toLocal()),
          )
        : l10n.recSaved;
    final date = DateFormat.MMMEd(l10n.localeName)
        .format(DateTime.parse(widget.scope.date));
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.recRankingCost, style: Theme.of(context).textTheme.bodySmall),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(l10n.recRankingCandidates(names.length)),
          children: [
            for (final name in names.values)
              Align(alignment: Alignment.centerLeft, child: Text(name)),
          ],
        ),
        const SizedBox(height: 8),
        Text(status),
        if (refresh.isLoading) const LinearProgressIndicator(),
        if (refresh.hasError) Text(l10n.recRefreshFailed),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: refresh.isLoading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.recRefresh),
          ),
        ),
        if (answer != null) ...[
          Text(switch (answer.dataQuality) {
            'complete' => l10n.recDataComplete,
            'insufficient' => l10n.recDataInsufficient,
            _ => l10n.recDataPartial,
          }),
          if (answer.ranking.isEmpty) Text(l10n.recRankingNone),
          for (var i = 0; i < answer.ranking.length; i++)
            _entry(
              context,
              answer.ranking[i],
              '${i + 1}. ${names[answer.ranking[i].waterbodyId]}',
            ),
          if (answer.excluded.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.recRankingExcluded),
              children: [
                for (final entry in answer.excluded)
                  _entry(context, entry, names[entry.waterbodyId]!),
              ],
            ),
          if (answer.missingData.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.recMissingHeading),
              children: [
                Text(l10n.recRankingMissing),
                for (final gap in answer.missingData.toSet())
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_gap(l10n, gap, names)),
                  ),
              ],
            ),
          if (answer.credits.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.recRankingSources),
              children: [
                for (final credit in answer.credits)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      credit,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
        ],
        if (request?.errorCode case final String code)
          Text(switch (code) {
            'quota_exhausted' => l10n.recQuotaExhausted,
            'ai_response_invalid' => l10n.recInvalid,
            'network_unknown' => l10n.recConnectionUnknown,
            _ => l10n.recServiceUnavailable,
          }),
        if (request?.phase == RecommendationRequestPhase.failed &&
            request?.quotaUnits == 0)
          Text(l10n.recFailedNoCharge),
        if (request?.phase == RecommendationRequestPhase.succeeded)
          Text(request?.quotaUnits == 0 ? l10n.recFree : l10n.recUnitUsed),
        if (pending && !retry) Text(l10n.recPending),
        if (pending && request.operationId == null && request.errorCode == null)
          Text(l10n.recWaiting),
        const SizedBox(height: 8),
        OutlinedButton(
          key: ValueKey('ranking-request-${widget.scope.date}'),
          onPressed: _busy || (pending && !retry)
              ? null
              : () => unawaited(_request()),
          child: Text(retry ? l10n.recResume : l10n.recRankingRequest),
        ),
      ],
    );
    if (widget.compact) {
      return ExpansionTile(
        title: Text(l10n.recRankingTitle),
        subtitle: Text(date),
        children: [content],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${l10n.recRankingTitle} · $date',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          content,
          const Divider(),
        ],
      ),
    );
  }

  String _gap(AppLocalizations l10n, String gap, Map<String, String> names) {
    final match = RegExp(r'^candidate_([1-9][0-9]*)_(.+)$').firstMatch(gap);
    if (match == null) return recommendationGap(l10n, gap);
    final index = int.tryParse(match[1]!);
    if (index == null || index > widget.scope.waterbodyIds.length) {
      return l10n.recOtherData;
    }
    final name = names[widget.scope.waterbodyIds[index - 1]];
    return '$name · ${recommendationGap(l10n, match[2]!)}';
  }

  Widget _entry(BuildContext context, RankedWaterbody entry, String name) {
    final l10n = AppLocalizations.of(context);
    final waterbody = widget.waterbodies.firstWhere(
      (w) => w.id == entry.waterbodyId,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(name, style: Theme.of(context).textTheme.titleSmall),
          if (entry.title != null) Text(entry.title!),
          Text(entry.reason),
          if (entry.regulations != 'allowed')
            Text(
              entry.regulations == 'prohibited'
                  ? l10n.recProhibited
                  : l10n.recLegalityUnknown,
            ),
          for (final warning in entry.warnings) Text(warning),
          if (entry.confidence != null)
            Text(
              l10n.recConfidence(
                NumberFormat('0.##', l10n.localeName).format(entry.confidence),
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (waterbody.latitude != null && waterbody.longitude != null)
            TextButton(
              onPressed: () {
                ref.read(mapFocusProvider.notifier).request = MapFocus(
                  waterbody.latitude!,
                  waterbody.longitude!,
                );
                context.go(AppRoutes.map);
              },
              child: Text(l10n.recRankingOpen),
            ),
        ],
      ),
    );
  }
}
