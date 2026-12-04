<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

interface DailyFacts
{
    /** @return array<string,mixed> */
    public function collect(DailyFactsRequest $request): array;
}
