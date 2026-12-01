<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use InvalidArgumentException;

/** One provider-defined meter in an integer base unit; meters need not be additive. */
final readonly class AiUsageUnit
{
    public function __construct(public string $meter, public int $quantity, public string $unit)
    {
        if (! preg_match('/^[a-z][a-z0-9_]{0,63}$/D', $meter) || $quantity < 0 || ! preg_match('/^[a-z][a-z0-9_]{0,31}$/D', $unit)) {
            throw new InvalidArgumentException('Invalid AI usage unit.');
        }
    }
}
