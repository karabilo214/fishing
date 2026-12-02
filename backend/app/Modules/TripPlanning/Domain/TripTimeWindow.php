<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Domain;

use DateTimeImmutable;
use InvalidArgumentException;

/** Possible instants in [start, end), never an assertion of a midnight departure. */
final readonly class TripTimeWindow
{
    public function __construct(public DateTimeImmutable $start, public DateTimeImmutable $end)
    {
        if ($start >= $end) {
            throw new InvalidArgumentException('The time window must be nonempty.');
        }
    }
}
