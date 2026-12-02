<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\Cache;

use InvalidArgumentException;

/** Explicitly selected fishing point, never a background GPS observation. */
final readonly class SelectedFishingPoint
{
    public function __construct(public float $latitude, public float $longitude)
    {
        if (! is_finite($latitude) || ! is_finite($longitude) || abs($latitude) > 90 || abs($longitude) > 180) {
            throw new InvalidArgumentException('Invalid selected fishing point.');
        }
    }

    /** @return list<float> */
    public function coordinates(): array
    {
        return [$this->latitude === 0.0 ? 0.0 : $this->latitude, $this->longitude === 0.0 ? 0.0 : $this->longitude];
    }
}
