import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_feedback_repository.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class RecommendationFeedbackControl extends ConsumerWidget {
  const new({required this.owner, required this.id, super.key});
  final String owner;
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(recommendationOwnerProvider) != owner) {
      return const SizedBox.shrink();
    }
    final l = AppLocalizations.of(context);
    final saved = ref
        .watch(recommendationFeedbackProvider((owner: owner, id: id)))
        .asData
        ?.value;
    String label(String response) => switch (response) {
      'helped' => l.feedbackHelped,
      'not_helped' => l.feedbackNotHelped,
      _ => l.feedbackNotTried,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (saved?.conflict == true) ...[
          Text(l.fishingSyncConflictTitle),
          if (saved?.response case final String response)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_outlined),
                const SizedBox(width: 4),
                Text(label(response)),
              ],
            ),
        ],
        Wrap(
          spacing: 8,
          children: [
            for (final response in feedbackResponses)
              ChoiceChip(
                label: Text(label(response)),
                selected:
                    (saved?.pendingResponse ?? saved?.response) == response,
                onSelected: (_) async {
                  try {
                    await ref
                        .read(recommendationFeedbackRepositoryProvider)
                        .choose(owner, id, response);
                    if (context.mounted) {
                      ref.read(syncCoordinatorProvider).requestSync();
                    }
                  } on Object {
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(l.errorUnknown)));
                    }
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}
