import 'dart:async';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/recommendations/domain/waterbody_ranking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

class WaterbodyRankingsRepository
    extends RecommendationOperations<WaterbodyRankingScope, WaterbodyRanking> {
  new(super.db, super.api, {required super.isOwner, super.clock})
    : super(
        readPath: '/recommendations/ranking',
        operationType: 'ai.waterbody_ranking',
        deliveryField: 'ranking',
        decode: WaterbodyRanking.fromJson,
      );
}

final waterbodyRankingsRepositoryProvider =
    Provider<WaterbodyRankingsRepository>((ref) {
      final repo = WaterbodyRankingsRepository(
        ref.watch(appDatabaseProvider),
        ref.watch(apiClientProvider),
        isOwner: (owner) => ref.read(recommendationOwnerProvider) == owner,
      );
      ref.onDispose(repo.dispose);
      return repo;
    });
final StreamProviderFamily<
  SavedRecommendation<WaterbodyRanking>,
  WaterbodyRankingScope
>
savedWaterbodyRankingProvider = StreamProvider.autoDispose
    .family<SavedRecommendation<WaterbodyRanking>, WaterbodyRankingScope>(
      (ref, scope) =>
          ref.watch(waterbodyRankingsRepositoryProvider).watch(scope),
    );
final StreamProviderFamily<RecommendationRequestRow?, WaterbodyRankingScope>
rankingRequestProvider = StreamProvider.autoDispose
    .family<RecommendationRequestRow?, WaterbodyRankingScope>(
      (ref, scope) =>
          ref.watch(waterbodyRankingsRepositoryProvider).watchRequest(scope),
    );

/// Shared by the cards and explanations. This performs a free read only.
final FutureProviderFamily<void, WaterbodyRankingScope> rankingRefreshProvider =
    FutureProvider.autoDispose.family<void, WaterbodyRankingScope>(
      (ref, scope) =>
          ref.watch(waterbodyRankingsRepositoryProvider).refresh(scope),
    );

final ProviderFamily<WaterbodyRanking?, WaterbodyRankingScope>
currentWaterbodyRankingProvider = Provider.autoDispose
    .family<WaterbodyRanking?, WaterbodyRankingScope>((ref, scope) {
      final saved = ref.watch(savedWaterbodyRankingProvider(scope)).value;
      final until = saved?.answer?.effectiveUntil;
      final now = ref.watch(recommendationClockProvider)().toUtc();
      if (until != null && until.isAfter(now)) {
        final timer = Timer(until.difference(now), ref.invalidateSelf);
        ref.onDispose(timer.cancel);
      }
      return (saved?.isCurrent(now) ?? false) ? saved!.answer : null;
    });
