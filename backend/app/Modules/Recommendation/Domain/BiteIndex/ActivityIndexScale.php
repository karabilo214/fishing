<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

/**
 * Display scale of the bite activity index (ADR-0013).
 *
 * The index expresses fish activity relative to typical conditions, not a probability of a
 * catch: I = 100 · r / (1 + r) with r = μ / μ_typ, the expected catch divided by the expected
 * catch of the species under typical conditions in comparable waterbodies of the region.
 * Typical conditions give 50. The shown value is clipped to [10, 85]: 85 is the most the
 * product ever shows, reached only when every factor is favourable (r ≥ 17/3).
 */
final class ActivityIndexScale
{
    public const float MINIMUM = 10.0;

    public const float MAXIMUM = 85.0;

    public const float TYPICAL = 50.0;

    public static function fromRateRatio(float $ratio): float
    {
        if (! is_finite($ratio) || $ratio <= 0.0) {
            throw new InvalidArgumentException('Positive finite rate ratio required.');
        }

        return max(self::MINIMUM, min(self::MAXIMUM, 100.0 * $ratio / (1.0 + $ratio)));
    }

    public static function intervalFromRateRatios(NumericInterval $ratios): NumericInterval
    {
        return new NumericInterval(self::fromRateRatio($ratios->minimum), self::fromRateRatio($ratios->maximum));
    }
}
