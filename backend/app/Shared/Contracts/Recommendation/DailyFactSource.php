<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use App\Shared\Contracts\Providers\GeoPoint;

interface DailyFactSource
{
    public const string TAG = 'recommendation.daily-fact-sources';

    /** @return array<string, FactSection> */
    public function collect(DailyFactsRequest $request, GeoPoint $location): array;
}
