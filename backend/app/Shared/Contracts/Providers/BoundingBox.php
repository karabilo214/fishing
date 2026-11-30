<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

use InvalidArgumentException;

/** WGS 84 bounding box (west, south, east, north). */
final readonly class BoundingBox
{
    public function __construct(public float $west, public float $south, public float $east, public float $north)
    {
        if ($south > $north || $south < -90.0 || $north > 90.0 || $west < -180.0 || $east > 180.0 || $west > $east) {
            throw new InvalidArgumentException('Invalid bounding box.');
        }
    }
}
