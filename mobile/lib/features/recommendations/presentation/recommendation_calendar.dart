import 'dart:async';

import 'package:fishtactix/features/recommendations/data/device_timezone.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/waterbody_rankings_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final recommendationTimezoneProvider = FutureProvider<String?>(
  (ref) => ref.watch(deviceTimezoneProvider).read(),
);

enum RecommendationPeriod { today, tomorrow, week }

class RecommendationPeriodController extends Notifier<RecommendationPeriod> {
  @override
  RecommendationPeriod build() => RecommendationPeriod.today;
  void select(RecommendationPeriod value) {
    if (state != value) state = value;
  }
}

final recommendationPeriodProvider =
    NotifierProvider<RecommendationPeriodController, RecommendationPeriod>(
      RecommendationPeriodController.new,
    );

final recommendationCalendarProvider = Provider<DateTime>((ref) {
  final now = ref.watch(recommendationClockProvider)();
  final next = now.isUtc
      ? DateTime.utc(now.year, now.month, now.day + 1)
      : DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(next.difference(now), ref.invalidateSelf);
  final lifecycle = AppLifecycleListener(
    onResume: () {
      ref
        ..invalidate(recommendationTimezoneProvider)
        ..invalidate(rankingRefreshProvider)
        ..invalidateSelf();
    },
  );
  ref
    ..onDispose(timer.cancel)
    ..onDispose(lifecycle.dispose);
  return now;
});
List<DateTime> recommendationDays(RecommendationPeriod period, DateTime now) =>
    [
      for (final offset
          in period == RecommendationPeriod.week
              ? List.generate(7, (i) => i)
              : [if (period == RecommendationPeriod.tomorrow) 1 else 0])
        DateTime(now.year, now.month, now.day + offset),
    ];
