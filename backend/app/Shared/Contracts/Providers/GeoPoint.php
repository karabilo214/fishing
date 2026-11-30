<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

use InvalidArgumentException;

/** WGS 84 point used to pick providers by coverage. */
final readonly class GeoPoint
{
    public function __construct(public float $latitude, public float $longitude)
    {
        if ($latitude < -90.0 || $latitude > 90.0 || $longitude < -180.0 || $longitude > 180.0) {
            throw new InvalidArgumentException('Coordinates out of range.');
        }
    }
}
