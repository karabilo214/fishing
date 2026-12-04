const feedbackEntity = 'recommendation_feedback';
const feedbackResponses = ['helped', 'not_helped', 'not_tried'];

/// Older cached deliveries remain readable without pretending to have a target.
List<String?> feedbackIds(Map<String, Object?> result, int count) {
  final ids = result['feedback_ids'];
  if (ids == null) return List.filled(count, null);
  if (ids is! List<Object?> ||
      ids.length != count ||
      ids.any((id) => id is! String || !isFeedbackId(id)) ||
      ids.toSet().length != count) {
    throw const FormatException('Invalid feedback targets.');
  }
  return ids.cast<String>();
}

bool isFeedbackId(String id) => RegExp(
  '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(id);
