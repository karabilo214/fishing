import 'dart:async';

import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_format.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/data/no_bite_repository.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_feedback_control.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class NoBitePanel extends ConsumerStatefulWidget {
  const new({required this.session, super.key});
  final FishingSession session;
  @override
  ConsumerState<NoBitePanel> createState() => _NoBitePanelState();
}

class _NoBitePanelState extends ConsumerState<NoBitePanel>
    with WidgetsBindingObserver {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  Timer? _timer;
  bool _busy = false;
  bool _checking = false;
  bool _dialog = false;
  bool get current =>
      mounted &&
      access.ownerId == widget.session.ownerId &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
  bool get foreground =>
      current &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
  bool get visible =>
      foreground &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      TickerMode.valuesOf(context).enabled;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(tick()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(tick()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> tick() async {
    if (_checking || !visible || _dialog || _busy) return;
    _checking = true;
    try {
      final repo = ref.read(noBiteRepositoryProvider);
      final scope = (owner: widget.session.ownerId, session: widget.session.id);
      final records =
          ref.read(noBiteAnalysesProvider(scope)).asData?.value ?? [];
      for (final saved in records) {
        if (saved.pending && saved.operationId != null) {
          await repo.poll(saved.owner, saved.id);
          break;
        }
      }
      if (!visible || widget.session.status != 'active') return;
      final ask = await repo.claimPrompt(
        widget.session.ownerId,
        widget.session.id,
        ref.read(recommendationClockProvider)().toUtc(),
        visible: () => visible && !_dialog && !_busy,
      );
      if (!ask || !visible) return;
      await analyze(automatic: true);
    } on Object {
      // A failed local read never opens a prompt or starts an analysis.
    } finally {
      _checking = false;
      _dialog = false;
    }
  }

  Future<void> analyze({bool automatic = false, String? recoverId}) async {
    if (!visible || _busy) return;
    final nowAccess = ref.read(mediaOwnerContextProvider);
    if (!automatic &&
        (!nowAccess.cloudAllowed || nowAccess.ownerId == 'guest')) {
      await context.push<void>('/login');
      return;
    }
    final l = AppLocalizations.of(context);
    _dialog = true;
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(recoverId == null ? l.noBiteTitle : l.recognitionRecover),
        content: SingleChildScrollView(
          child: Text(
            '${automatic ? '${l.noBiteQuestion}\n\n' : ''}'
            '${recoverId == null ? '' : '${l.recognitionRecoverConsent}\n\n'}'
            '${l.noBiteDisclosure}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l.tackleCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l.confirmButton),
          ),
        ],
      ),
    );
    _dialog = false;
    if (yes != true || !mounted || !foreground) return;
    if (!ref.read(mediaOwnerContextProvider).cloudAllowed ||
        access.ownerId == 'guest') {
      await context.push<void>('/login');
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = ref.read(noBiteRepositoryProvider);
      if (recoverId != null) {
        await repo.submit(widget.session.ownerId, recoverId);
      } else {
        await repo.start(
          widget.session.ownerId,
          widget.session.id,
          l.localeName.split('_').first,
        );
      }
    } on Object catch (error) {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is NoBiteSyncPending
                  ? l.fishingSyncNotDelivered
                  : l.recServiceUnavailable,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.watch(mediaOwnerContextProvider);
    if (!current) return const SizedBox.shrink();
    final records =
        ref
            .watch(
              noBiteAnalysesProvider((
                owner: widget.session.ownerId,
                session: widget.session.id,
              )),
            )
            .asData
            ?.value ??
        [];
    final language = l.localeName.split('_').first;
    final target = widget.session.status == 'active'
        ? ref.watch(fishingTargetProvider(widget.session.ownerId)).asData?.value
        : null;
    final selected = widget.session.status == 'active'
        ? ref
              .watch(
                fishingForecastContextProvider((
                  owner: widget.session.ownerId,
                  id: widget.session.id,
                )),
              )
              .asData
              ?.value
        : null;
    bool sameContext(Map<String, Object?> scope) {
      if (widget.session.status != 'active') return true;
      if (scope['target_species'] != target) return false;
      if (selected == null) return false;
      if (scope.isEmpty) {
        return selected.waterbodyId == widget.session.input.waterbodyId &&
            selected.point ==
                (widget.session.input.section ?? widget.session.input.point);
      }
      if (scope['waterbody_id'] != selected.waterbodyId) return false;
      final point = scope['selected_point'];
      if (point == null) return selected.point == null;
      return point is Map<String, Object?> &&
          selected.point != null &&
          point['latitude'] == selected.point!.latitude &&
          point['longitude'] == selected.point!.longitude;
    }

    final pending = records
        .where(
          (r) =>
              r.language == language &&
              r.pending &&
              (widget.session.status != 'active' ||
                  r.requestContext['target_species'] == target),
        )
        .firstOrNull;
    final saved =
        records
            .where(
              (r) => r.language == language && sameContext(r.requestContext),
            )
            .firstOrNull ??
        pending;
    if (widget.session.status != 'active' && saved == null) {
      return const SizedBox.shrink();
    }
    final answer = saved?.answer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.session.status == 'active')
          OutlinedButton.icon(
            key: const ValueKey('no-bite-analyze'),
            onPressed: _busy || pending?.operationId != null
                ? null
                : () => analyze(recoverId: pending?.id),
            icon: const Icon(Icons.psychology_outlined),
            label: Text(pending == null ? l.noBiteTitle : l.recognitionRecover),
          ),
        if (widget.session.status != 'active' &&
            pending != null &&
            pending.operationId == null)
          OutlinedButton(
            onPressed: _busy ? null : () => analyze(recoverId: pending.id),
            child: Text(l.recognitionRecover),
          ),
        if (saved?.errorCode == 'sync_pending') Text(l.fishingSyncNotDelivered),
        if (_busy) const LinearProgressIndicator(),
        if (saved?.pending == true) Text(l.recognitionPending),
        if (saved?.phase == 'uncertain') Text(l.recognitionRecoverConsent),
        if (saved?.phase == 'failed') Text(l.recServiceUnavailable),
        if (answer != null) ...[
          Text(l.recSaved, style: Theme.of(context).textTheme.bodySmall),
          Text(
            fishingDate(answer.checkedAt, l),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (answer.advice.isEmpty) Text(l.recUnavailable),
          for (final advice in answer.advice)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      advice.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(advice.reason),
                    for (final warning in advice.warnings) Text(warning),
                    if (advice.feedbackId != null)
                      RecommendationFeedbackControl(
                        owner: widget.session.ownerId,
                        id: advice.feedbackId!,
                      ),
                  ],
                ),
              ),
            ),
          for (final warning in answer.warnings) Text(warning),
          if (answer.missingData.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l.recMissingHeading),
              children: [
                Text(
                  {
                    for (final gap in answer.missingData)
                      recommendationGap(l, gap),
                  }.join(', '),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
