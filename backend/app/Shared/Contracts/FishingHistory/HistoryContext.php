<?php

declare(strict_types=1);

namespace App\Shared\Contracts\FishingHistory;

use InvalidArgumentException;

/** Optional known targets; a day-wide recommendation deliberately has no invented hour. */
final readonly class HistoryContext
{
    public function __construct(public ?int $localMinute = null, public ?string $scientificName = null)
    {
        if ($localMinute !== null && ($localMinute < 0 || $localMinute > 1439)
            || $scientificName !== null && preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $scientificName) !== 1) {
            throw new InvalidArgumentException('Invalid history selection context.');
        }
    }
}
