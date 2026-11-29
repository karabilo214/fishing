<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class NumericInterval
{
    public function __construct(public float $minimum, public float $maximum)
    {
        if (! is_finite($minimum) || ! is_finite($maximum) || $minimum > $maximum) {
            throw new InvalidArgumentException('Invalid finite interval.');
        }
    }

    /** @return array{float, float} */
    public function toArray(): array
    {
        return [$this->minimum, $this->maximum];
    }
}
