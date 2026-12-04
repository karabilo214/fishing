<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Shared\Contracts\Ai\CheckedAiAnswer;

final readonly class DailyRecommendationDelivery
{
    public function __construct(private \App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets $feedback) {}

    /** @return array<string, mixed> */
    public function result(string $owner, CheckedAiAnswer $answer, string $taskVersion, bool $cached, string $inputJson): array
    {
        return ['feedback_ids' => $this->feedback->register($owner, $answer, $taskVersion), 'cache_valid_until' => DailyRecommendationValidity::cacheUntil($inputJson, $answer), 'recommendation' => json_decode($answer->json(), true, flags: JSON_THROW_ON_ERROR),
            'task_version' => $taskVersion, 'cached' => $cached, 'checked_at' => $answer->checkedAt,
            'regulations' => $answer->regulations->value, 'warnings' => $answer->warnings];
    }
}
