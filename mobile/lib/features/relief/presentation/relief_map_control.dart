import 'dart:async';

import 'package:fishtactix/features/relief/data/relief_repository.dart';
import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_layer.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

final StreamProviderFamily<ReliefMapView, (String, String)>
reliefMapViewProvider = StreamProvider.autoDispose
    .family<ReliefMapView, (String, String)>(
      (ref, key) => ref
          .watch(reliefRepositoryProvider)
          .watchGroup(key.$1, key.$2)
          .map((rows) => ReliefMapView.fromSnapshots(key.$1, key.$2, rows)),
    );

/// SQLite-only control with an explicit choice between multiple sources.
class ReliefMapControl extends ConsumerStatefulWidget {
  const new({
    required this.body,
    required this.sources,
    required this.onChanged,
    this.profile,
    this.styleEpoch = 0,
    super.key,
  });
  final String body;
  final Map<String, String> sources;
  final Future<void> Function(ReliefMapView? view) onChanged;
  final ReliefMapView? profile;
  final int styleEpoch;
  @override
  ConsumerState<ReliefMapControl> createState() => _ReliefMapControlState();
}

class _ReliefMapControlState extends ConsumerState<ReliefMapControl> {
  bool _enabled = false;
  bool _failed = false;
  String? _source;
  String? _lastRender;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    if (widget.sources.length == 1) _source = widget.sources.keys.single;
  }

  @override
  void didUpdateWidget(covariant ReliefMapControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body || !widget.sources.containsKey(_source)) {
      _source = widget.sources.length == 1 ? widget.sources.keys.single : null;
      _enabled = false;
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  void _sync(ReliefMapView? view, ReliefMapStyle style) {
    final next =
        '$_enabled/$_source/${widget.styleEpoch}/${view?.key}/${style.key}';
    if (_lastRender == next) return;
    _lastRender = next;
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      unawaited(() async {
        try {
          await widget.onChanged(_enabled ? view : null);
          if (mounted && generation == _generation && _failed) {
            setState(() => _failed = false);
          }
        } on Object {
          if (mounted && generation == _generation) {
            setState(() => _failed = true);
          }
        }
      }());
    });
  }

  Future<void> _chooseSource() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in widget.sources.entries)
              ListTile(
                minTileHeight: 56,
                title: Text(entry.value),
                trailing: _source == entry.key ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, entry.key),
              ),
          ],
        ),
      ),
    );
    if (source != null && mounted && widget.sources.containsKey(source)) {
      setState(() {
        _source = source;
        _enabled = true;
      });
    }
  }

  Future<void> _info(ReliefMapView? view, ReliefMapStyle style) async {
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.reliefDetails,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final entry in widget.sources.entries)
                  ListTile(
                    minTileHeight: 56,
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.value),
                    trailing: _source == entry.key
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () {
                      Navigator.pop(context);
                      setState(() {
                        _source = entry.key;
                        _enabled = true;
                      });
                    },
                  ),
                if (view?.profile != true) _Legend(style: style),
                if (view == null || !view.hasFeatures) Text(l10n.noData),
                if (view?.partial == true) Text(l10n.reliefPartial),
                if (view?.scoped == true) Text(l10n.reliefScoped),
                if (view != null) ...[
                  for (final raw in view.surveyDates)
                    Text(
                      l10n.reliefSurveyDate(
                        DateFormat.yMMMd(l10n.localeName)
                            .format(DateTime.parse(raw)),
                      ),
                    ),
                  if (view.checkedAt case final date?)
                    Text(
                      l10n.fishingCachedAt(
                        DateFormat.yMMMd(l10n.localeName)
                            .add_Hm()
                            .format(date.toLocal()),
                      ),
                    ),
                  for (final attribution in view.attributions)
                    Text(attribution),
                ],
                const SizedBox(height: 8),
                Text(l10n.mapNotForNavigation),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = _source;
    final profile = source == ReliefMapView.profileDataset
        ? widget.profile
        : null;
    final state = source == null || source == ReliefMapView.profileDataset
        ? null
        : ref.watch(reliefMapViewProvider((widget.body, source)));
    final view = profile ?? (state?.hasError == true ? null : state?.value);
    final style = ReliefMapStyle.fromTheme(Theme.of(context));
    _sync(view, style);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SizedBox(
                    height: 56,
                    child: FilterChip(
                      label: Text(
                        l10n.reliefTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: _enabled,
                      avatar: const Icon(Icons.layers_outlined),
                      onSelected: (value) {
                        if (value && _source == null) {
                          unawaited(_chooseSource());
                        } else {
                          setState(() => _enabled = value);
                        }
                      },
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.reliefDetails,
                  onPressed: () => unawaited(_info(view, style)),
                  icon: const Icon(Icons.info_outline),
                ),
              ],
            ),
            if (_enabled) ...[
              if (state?.isLoading == true)
                const LinearProgressIndicator()
              else if (_failed)
                Text(l10n.reliefRenderFailed)
              else if (view?.hasFeatures != true)
                Text(l10n.noData)
              else if (view?.profile != true)
                _Legend(style: style),
              if (view?.partial == true)
                Text(
                  l10n.reliefPartial,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const new({required this.style});
  final ReliefMapStyle style;
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _entry(l10n.reliefBoundary, style.boundary, 0),
        _entry(l10n.reliefDeeper, style.deeper, 3),
        _entry(l10n.reliefShallower, style.shallower, 1),
      ],
    );
  }

  Widget _entry(String label, String hex, int dash) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(24, 10),
          painter: _LegendLine(
            Color(int.parse(hex.substring(1), radix: 16) | 0xff000000),
            dash,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(child: Text(label, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );
}

class _LegendLine extends CustomPainter {
  const new(this.color, this.dash);
  final Color color;
  final int dash;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5;
    if (dash == 0) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        paint,
      );
      return;
    }
    for (var x = 0.0; x < size.width; x += (dash + 2) * 2.5) {
      final end = (x + dash * 2.5).clamp(0.0, size.width);
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(end, size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LegendLine oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dash != dash;
}
