import 'dart:async';

import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/recommendations/domain/waterbody_ranking.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_calendar.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_feedback_control.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_labels.dart';
import 'package:fishtactix/features/recommendations/presentation/waterbody_ranking_day.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Read-only background refresh; a model request needs an explicit signed-in
/// tap.
class RecommendationsSection extends ConsumerStatefulWidget {
  const new({
    required this.waterbodies,
    this.selectedPoint,
    this.embedded = false,
    super.key,
  });
  final List<SuggestedWaterbody> waterbodies;
  final RiverSection? selectedPoint;
  final bool embedded;
  @override
  ConsumerState<RecommendationsSection> createState() =>
      _RecommendationsSectionState();
}

class _RecommendationsSectionState
    extends ConsumerState<RecommendationsSection> {
  late final AppLifecycleListener _lifecycle;
  String? _selected;
  String _signature = '';
  List<RecommendationScope> _scopes = const [];
  bool _visible = true;
  bool _refreshing = false;
  bool _refreshFailed = false;
  bool _polling = false;
  bool _pollPaused = false;
  String? _requesting;
  int _epoch = 0;
  Timer? _poll;
  Timer? _expiry;
  DateTime? _expiryAt;

  RecommendationsRepository get _repository =>
      ref.read(recommendationsRepositoryProvider);
  DateTime get _now => ref.read(recommendationClockProvider)();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _visible = state == AppLifecycleState.resumed;
        if (!_visible) {
          _poll?.cancel();
          _poll = null;
        } else if (mounted) {
          setState(() {
            _signature = '';
            _pollPaused = false;
          });
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll?.cancel();
    _expiry?.cancel();
    super.dispose();
  }

  void _bind(List<RecommendationScope> scopes) {
    final signature = scopes.map((s) => '${s.userId}:${s.key}').join(';');
    if (_signature == signature) return;
    _signature = signature;
    _scopes = scopes;
    _epoch++;
    _poll?.cancel();
    _poll = null;
    _pollPaused = false;
    final epoch = _epoch;
    unawaited(
      Future.microtask(() async {
        if (mounted && epoch == _epoch) await _refresh();
      }),
    );
  }

  Future<void> _refresh() async {
    final epoch = _epoch;
    final scopes = _scopes;
    if (scopes.isEmpty || !_visible) return;
    setState(() {
      _refreshing = true;
      _refreshFailed = false;
      _pollPaused = false;
    });
    var failed = false;
    for (final scope in scopes) {
      if (!mounted || epoch != _epoch || !_visible) break;
      try {
        await _repository.refresh(scope);
      } on AppFailure {
        failed = true;
        break;
      }
    }
    if (mounted && epoch == _epoch) {
      setState(() {
        _refreshing = false;
        _refreshFailed = failed;
      });
      await _pollRequests();
    }
  }

  Future<void> _request(RecommendationScope scope) async {
    if (_requesting != null) return;
    setState(() {
      _requesting = scope.key;
      _pollPaused = false;
    });
    try {
      await _repository.request(scope);
    } on AppFailure {
      /* State is persisted with the original request key. */
    } finally {
      if (mounted) setState(() => _requesting = null);
    }
  }

  Future<void> _pollRequests() async {
    if (_polling || !_visible || _pollPaused || !mounted) return;
    _polling = true;
    final epoch = _epoch;
    try {
      for (final scope in _scopes) {
        if (!mounted || epoch != _epoch || !_visible) break;
        try {
          await _repository.resume(scope);
        } on AppFailure {
          if (epoch == _epoch) _pollPaused = true;
          break;
        }
      }
    } finally {
      _polling = false;
      if (mounted) setState(() {});
    }
  }

  void _schedulePoll(bool pending) {
    if (!pending || !_visible || _pollPaused) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    _poll ??= Timer(const Duration(seconds: 2), () {
      _poll = null;
      unawaited(_pollRequests());
    });
  }

  void _scheduleExpiry(
    List<SavedRecommendation<RecommendationResult>?> answers,
  ) {
    final dates = [
      for (final saved in answers)
        if (saved?.answer?.effectiveUntil case final DateTime until)
          if (until.isAfter(_now)) until,
    ]..sort();
    final next = dates.firstOrNull;
    if (next == _expiryAt) return;
    _expiry?.cancel();
    _expiryAt = next;
    if (next != null) {
      _expiry = Timer(next.difference(_now), () {
        if (mounted) setState(() => _expiryAt = null);
      });
    }
  }

  Widget _frame({required Widget child}) =>
      widget.embedded ? child : Card(child: child);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final period = ref.watch(recommendationPeriodProvider);
    final calendar = ref.watch(recommendationCalendarProvider);
    final owner = ref.watch(recommendationOwnerProvider);
    final heading = Text(
      l10n.recTitle,
      style: Theme.of(context).textTheme.titleLarge,
    );
    if (owner == null) {
      _poll?.cancel();
      _poll = null;
      _signature = '';
      _scopes = const [];
      _epoch++;
      return _frame(
        child: Padding(
          padding: widget.embedded ? EdgeInsets.zero : const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              const SizedBox(height: 8),
              Text(l10n.recGuest),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => unawaited(context.push(AppRoutes.login)),
                child: Text(l10n.recSignIn),
              ),
            ],
          ),
        ),
      );
    }
    if (widget.waterbodies.isEmpty) {
      _poll?.cancel();
      _poll = null;
      _signature = '';
      _scopes = const [];
      _epoch++;
      return _frame(
        child: Padding(
          padding: widget.embedded ? EdgeInsets.zero : const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: 8),
              Text(l10n.recNoWaterbody),
            ],
          ),
        ),
      );
    }
    final ids = widget.waterbodies.map((w) => w.id).toSet();
    final selected = ids.contains(_selected)
        ? _selected!
        : widget.waterbodies.first.id;
    return _frame(
      child: Padding(
        padding: widget.embedded ? EdgeInsets.zero : const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: selected,
              isExpanded: true,
              decoration: InputDecoration(labelText: l10n.recChooseWaterbody),
              items: [
                for (final w in widget.waterbodies)
                  DropdownMenuItem(
                    value: w.id,
                    child: Text(
                      w.localizedName(l10n.localeName) ??
                          l10n.mapUnnamedWaterbody,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _selected = value),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final option in RecommendationPeriod.values)
                  ChoiceChip(
                    label: Text(switch (option) {
                      RecommendationPeriod.today => l10n.weatherToday,
                      RecommendationPeriod.tomorrow => l10n.recTomorrow,
                      RecommendationPeriod.week => l10n.recWeek,
                    }),
                    selected: option == period,
                    onSelected: (_) => ref
                        .read(recommendationPeriodProvider.notifier)
                        .select(option),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.recNotGuaranteed,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(l10n.recCost, style: Theme.of(context).textTheme.bodySmall),
            FutureBuilder<String?>(
              future: ref.watch(recommendationTimezoneProvider.future),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                final timezone = snapshot.data;
                if (timezone == null) {
                  return Column(
                    children: [
                      Text(l10n.recTimezoneUnavailable),
                      TextButton(
                        onPressed: () =>
                            ref.invalidate(recommendationTimezoneProvider),
                        child: Text(l10n.recRefresh),
                      ),
                    ],
                  );
                }
                final now = _now;
                final days = recommendationDays(period, calendar);
                final scopes = [
                  for (final day in days)
                    RecommendationScope(
                      userId: owner,
                      selectedPoint: widget.selectedPoint,
                      waterbodyId: selected,
                      date: RecommendationScope.day(day),
                      timezone: timezone,
                      language: Localizations.localeOf(context).languageCode,
                    ),
                ];
                _bind(scopes);
                final answers = [
                  for (final scope in scopes)
                    ref.watch(savedRecommendationProvider(scope)).value,
                ];
                final requests = [
                  for (final scope in scopes)
                    ref.watch(recommendationRequestProvider(scope)).value,
                ];
                _schedulePoll(
                  requests.any(
                    (r) =>
                        r != null &&
                        r.operationId != null &&
                        RecommendationsRepository.pending(r.phase),
                  ),
                );
                _scheduleExpiry(answers);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Text(
                      l10n.recTimezone(timezone),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    if (period != RecommendationPeriod.today)
                      Text(
                        l10n.recFuture,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _refreshing ? null : _refresh,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.recRefresh),
                      ),
                    ),
                    if (_refreshing) const LinearProgressIndicator(),
                    if (_refreshFailed) _Notice(text: l10n.recRefreshFailed),
                    if (widget.waterbodies.length > 64)
                      Text(l10n.recRankingTooMany),
                    for (var i = 0; i < scopes.length; i++) ...[
                      if (widget.waterbodies.length >= 2 &&
                          widget.waterbodies.length <= 64)
                        WaterbodyRankingDay(
                          key: ValueKey('ranking-${scopes[i].date}'),
                          scope: WaterbodyRankingScope(
                            userId: owner,
                            waterbodyIds: widget.waterbodies.map((w) => w.id),
                            date: scopes[i].date,
                            timezone: timezone,
                            language: scopes[i].language,
                          ),
                          waterbodies: widget.waterbodies,
                          compact: scopes.length > 1,
                        ),
                      _DayCard(
                        owner: owner,
                        day: days[i],
                        saved: answers[i],
                        request: requests[i],
                        now: now,
                        currentAllowed: !_refreshFailed,
                        compact: scopes.length > 1,
                        busy: _requesting != null,
                        onRequest: () => unawaited(_request(scopes[i])),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const new({
    required this.owner,
    required this.day,
    required this.saved,
    required this.request,
    required this.now,
    required this.currentAllowed,
    required this.compact,
    required this.busy,
    required this.onRequest,
  });
  final String owner;
  final DateTime day;
  final SavedRecommendation<RecommendationAnswer>? saved;
  final RecommendationRequestRow? request;
  final DateTime now;
  final bool currentAllowed;
  final bool compact;
  final bool busy;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final answer = saved?.answer;
    final pending =
        request != null && RecommendationsRepository.pending(request!.phase);
    final retry =
        pending && (request!.operationId == null || request!.errorCode != null);
    final current = currentAllowed && (saved?.isCurrent(now) ?? false);
    final status = answer == null
        ? l10n.recEmpty
        : answer.effectiveUntil == null
        ? l10n.recUnknownValidity
        : current
        ? l10n.recFreshUntil(
            DateFormat.Hm(l10n.localeName)
                .format(answer.effectiveUntil!.toLocal()),
          )
        : l10n.recSaved;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(status, style: Theme.of(context).textTheme.bodySmall),
        if (answer != null) ...[
          const SizedBox(height: 8),
          Text(switch (answer.dataQuality) {
            'complete' => l10n.recDataComplete,
            'insufficient' => l10n.recDataInsufficient,
            _ => l10n.recDataPartial,
          }),
          if (answer.regulations != 'allowed')
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _Notice(
                critical: answer.regulations == 'prohibited',
                text: answer.regulations == 'prohibited'
                    ? l10n.recProhibited
                    : l10n.recLegalityUnknown,
              ),
            ),
          if (answer.advice.isEmpty) Text(l10n.recUnavailable),
          for (final advice in answer.advice)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    advice.title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(advice.reason),
                  if (advice.feedbackId case final String id)
                    RecommendationFeedbackControl(owner: owner, id: id),
                  for (final warning in advice.warnings) Text(warning),
                  if (advice.confidence != null)
                    Text(
                      l10n.recConfidence(
                        NumberFormat(
                          '0.##',
                          l10n.localeName,
                        ).format(advice.confidence),
                      ),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          if (answer.missingData.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.recMissingHeading),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    {
                      for (final gap in answer.missingData)
                        recommendationGap(l10n, gap),
                    }.join(', '),
                  ),
                ),
              ],
            ),
        ],
        if (request?.errorCode case final String code)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_error(l10n, code)),
          ),
        if (request?.phase == RecommendationRequestPhase.failed &&
            request?.quotaUnits == 0)
          Text(l10n.recFailedNoCharge),
        if (request?.phase == RecommendationRequestPhase.succeeded)
          Text(
            request?.quotaUnits == 0 ? l10n.recFree : l10n.recUnitUsed,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 8),
        if (pending && !retry) Text(l10n.recPending),
        if (pending &&
            request?.operationId == null &&
            request?.errorCode == null)
          Text(l10n.recWaiting),
        FilledButton(
          onPressed: busy || (pending && !retry) ? null : onRequest,
          child: Text(retry ? l10n.recResume : l10n.recRequest),
        ),
      ],
    );
    final date = DateFormat.MMMEd(l10n.localeName).format(day);
    if (compact) {
      return ExpansionTile(
        title: Text(date),
        subtitle: Text(status),
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 12), child: content),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(date, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          content,
        ],
      ),
    );
  }

  static String _error(AppLocalizations l10n, String code) => switch (code) {
    'quota_exhausted' => l10n.recQuotaExhausted,
    'ai_response_invalid' => l10n.recInvalid,
    'network_unknown' => l10n.recConnectionUnknown,
    _ => l10n.recServiceUnavailable,
  };
}

class _Notice extends StatelessWidget {
  const new({required this.text, this.critical = false});
  final String text;
  final bool critical;
  @override
  Widget build(BuildContext context) => InformationNotice(
    text: text,
    accent: context.appColors.warning,
    critical: critical,
  );
}
