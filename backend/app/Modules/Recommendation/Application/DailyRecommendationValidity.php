<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Shared\Contracts\Ai\CheckedAiAnswer;
use DateTimeImmutable;
use stdClass;

/** The delivery bound is explicit so offline clients never inherit a longer model estimate. */
final class DailyRecommendationValidity
{
    public static function cacheUntil(string $inputJson, CheckedAiAnswer $checked): ?string
    {
        $input = json_decode($inputJson, flags: JSON_THROW_ON_ERROR);
        $answer = json_decode($checked->json(), flags: JSON_THROW_ON_ERROR);
        if (! $answer instanceof stdClass || ! is_string($answer->valid_until ?? null) || $answer->status === 'unavailable'
            || ! $input instanceof stdClass || ! $input->facts instanceof stdClass) {
            return null;
        }
        $facts = $input->facts;
        if (! $facts->period instanceof stdClass || ! is_string($facts->period->end_exclusive)
            || ! $facts->sections instanceof stdClass || ! $facts->sections->weather instanceof stdClass) {
            return null;
        }
        $weather = $facts->sections->weather;
        if (! is_array($weather->sources)) {
            return null;
        }
        $until = min(new DateTimeImmutable($answer->valid_until), new DateTimeImmutable($facts->period->end_exclusive));
        foreach ([$weather, ...$weather->sources] as $source) {
            if (! $source instanceof stdClass || ! is_string($source->expires_at ?? null)) {
                return null;
            }
            $until = min($until, new DateTimeImmutable($source->expires_at));
        }
        return $until->format(DATE_ATOM);
    }
}
