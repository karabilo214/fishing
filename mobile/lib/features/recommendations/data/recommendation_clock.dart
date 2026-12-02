import 'package:flutter_riverpod/flutter_riverpod.dart';

final recommendationClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
