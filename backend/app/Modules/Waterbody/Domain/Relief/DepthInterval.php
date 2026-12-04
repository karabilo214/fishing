<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Domain\Relief;

use InvalidArgumentException;

/** Depth below a common survey datum, in metres. No midpoint is inferred. */
final readonly class DepthInterval
{
    public function __construct(public float $min, public float $max)
    {
        if (!is_finite($min) || !is_finite($max) || $min < 0 || $max < $min) {
            throw new InvalidArgumentException('Invalid depth interval.');
        }
    }

    /** Signed change from this zone to the other; positive means deeper.
     * @return array{min_m:float,max_m:float,direction:string}
     */
    public function changeTo(self $other): array
    {
        $min = $other->min - $this->max;
        $max = $other->max - $this->min;
        if (!is_finite($min) || !is_finite($max)) {
            throw new InvalidArgumentException('Depth difference overflow.');
        }
        return ['min_m' => $min, 'max_m' => $max, 'direction' => $min > 0 ? 'deeper' : ($max < 0 ? 'shallower' : 'undetermined')];
    }
}
