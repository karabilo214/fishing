<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use InvalidArgumentException;

/** Missing meters/cost remain unknown. Cached/reasoning token subsets are not summed into totals. */
final readonly class AiUsageReport
{
    /** @var list<AiUsageUnit> */
    public array $units;

    /** @param array<array-key, mixed> $units */
    public function __construct(array $units = [], public ?AiReportedCost $cost = null)
    {
        $meters = [];
        $items = [];
        if (! array_is_list($units) || count($units) > 64) {
            throw new InvalidArgumentException('Invalid AI usage report.');
        }
        foreach ($units as $unit) {
            if (! $unit instanceof AiUsageUnit || isset($meters[$unit->meter])) {
                throw new InvalidArgumentException('Invalid or duplicate AI usage meter.');
            }
            $meters[$unit->meter] = true;
            $items[] = $unit;
        }
        $this->units = $items;
    }
}
