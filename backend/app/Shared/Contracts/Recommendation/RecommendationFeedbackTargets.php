<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use App\Shared\Contracts\Ai\CheckedAiAnswer;

interface RecommendationFeedbackTargets
{
    /** @return list<string> Immutable owner-scoped IDs, in recommendation order. */
    public function register(string $owner, CheckedAiAnswer $answer, string $taskVersion): array;
}
