import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps an explanation beside its item without taking space in the page body.
class ExplanationButton extends StatelessWidget {
  const new({
    required this.title,
    required this.message,
    this.style,
    super.key,
  });

  final String title;
  final String message;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) => IconButton(
    style: style,
    tooltip: '${AppLocalizations.of(context).informationButton}: $title',
    icon: const Icon(Icons.info_outline),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(MaterialLocalizations.of(dialog).closeButtonLabel),
          ),
        ],
      ),
    ),
  );
}

class ExplanationLabel extends StatelessWidget {
  const new({
    required this.label,
    required this.message,
    this.style,
    this.buttonKey,
    super.key,
  });

  final String label;
  final String message;
  final TextStyle? style;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label, style: style)),
      ExplanationButton(key: buttonKey, title: label, message: message),
    ],
  );
}

/// Joined action and help segments share one outline, like an input group.
class ActionWithExplanation extends StatelessWidget {
  const new({
    required this.label,
    required this.message,
    required this.onPressed,
    this.infoKey,
    super.key,
  });
  final String label;
  final String message;
  final VoidCallback? onPressed;
  final Key? infoKey;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline;
    return DecoratedBox(
      key: const ValueKey('joined-action-outline'),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(
                    shape: const RoundedRectangleBorder(),
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: onPressed,
                  child: Text(label),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: color),
              ExplanationButton(
                key: infoKey,
                title: label,
                message: message,
                style: IconButton.styleFrom(
                  shape: const RoundedRectangleBorder(),
                  minimumSize: const Size(48, 48),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
