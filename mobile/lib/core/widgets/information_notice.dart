import 'package:material_ui/material_ui.dart';

/// Quiet context information with a readable message and the original accent.
/// Critical notices keep a stronger outline, weight and warning icon.
class InformationNotice extends StatelessWidget {
  const new({
    required this.text,
    this.accent,
    this.icon = Icons.info_outline,
    this.critical = false,
    super.key,
  });
  final String text;
  final Color? accent;
  final IconData icon;
  final bool critical;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = this.accent ?? theme.colorScheme.secondaryContainer;
    return Semantics(
      liveRegion: critical,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accent.withValues(alpha: critical ? 0.16 : 0.08),
            theme.colorScheme.surface,
          ),
          border: Border.all(color: accent, width: critical ? 2 : 1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                critical ? Icons.warning_amber_rounded : icon,
                color: theme.colorScheme.onSurface,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: critical ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
