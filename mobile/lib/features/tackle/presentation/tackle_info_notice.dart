import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:material_ui/material_ui.dart';

/// Shared presentation for local storage and recognition explanations.
class TackleInfoNotice extends StatelessWidget {
  const new(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: InformationNotice(
        text: message,
        accent: scheme.secondaryContainer,
      ),
    );
  }
}
