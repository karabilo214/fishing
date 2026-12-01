import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/features/weather/domain/weather_alerts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Official weather warnings at the weather point (spec §4, roadmap 2.2.3),
/// shown as issued. Where no service is responsible, says so instead of
/// claiming there are no warnings.
class AlertsSection extends StatelessWidget {
  const new({required this.alerts, required this.now, super.key});

  final AlertsFacts alerts;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final active = alerts.activeAt(now);
    if (active.isEmpty) {
      return Row(
        children: [
          Icon(
            alerts.covered ? Icons.verified_outlined : Icons.info_outline,
            size: 20,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              alerts.covered ? l10n.alertsNone : l10n.alertsNotCovered,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.alertsTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final alert in active) ...[
          _AlertCard(alert: alert),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _AlertCard extends StatelessWidget {
  const new({required this.alert});

  final WeatherAlertItem alert;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final locale = Localizations.localeOf(context);
    final texts = alert.textsFor(locale.languageCode);
    final color = alert.level == AlertLevel.red
        ? colors.danger
        : colors.warning;
    final when = DateFormat.MMMEd(locale.toLanguageTag()).add_Hm();
    String time(DateTime value) => when.format(value.toLocal());

    final level = switch (alert.level) {
      AlertLevel.yellow => l10n.alertLevelYellow,
      AlertLevel.orange => l10n.alertLevelOrange,
      AlertLevel.red => l10n.alertLevelRed,
      null => null,
    };
    final period = switch ((alert.onset, alert.expires)) {
      (final DateTime start, final DateTime end) => l10n.alertPeriod(
        time(start),
        time(end),
      ),
      (null, final DateTime end) => l10n.alertUntil(time(end)),
      _ => null,
    };
    final subtitle = [?level, ?period, ?alert.areaDescription].join(' · ');

    Widget section(String? title, String? body) => body == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(title, style: theme.textTheme.labelLarge),
                Text(body, style: theme.textTheme.bodyMedium),
              ],
            ),
          );

    return Material(
      color: color.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(Icons.warning_amber_rounded, color: color, size: 32),
        title: Text(
          texts.headline ?? alert.eventName ?? l10n.alertsTitle,
          style: theme.textTheme.titleSmall,
        ),
        subtitle: subtitle.isEmpty
            ? null
            : Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          section(null, texts.description),
          section(l10n.alertConsequences, texts.consequences),
          section(l10n.alertInstruction, texts.instruction),
          // The full list of areas; the collapsed line may cut it short.
          section(null, alert.areaDescription),
          Text(
            l10n.alertSource(alert.attribution),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
