<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use InvalidArgumentException;

/**
 * WGS 84 position for weather lookups, rounded to 2 decimals (~1 km).
 *
 * Forecast models are coarser than 1 km, so nothing is lost; the rounding improves cache
 * reuse and keeps the user's exact position out of provider requests and cache keys.
 */
final readonly class Coordinates
{
    public float $latitude;

    public float $longitude;

    public function __construct(float $latitude, float $longitude)
    {
        if (! is_finite($latitude) || ! is_finite($longitude) || abs($latitude) > 90 || abs($longitude) > 180) {
            throw new InvalidArgumentException('Coordinates out of range.');
        }
        $this->latitude = round($latitude, 2);
        $this->longitude = round($longitude, 2);
    }

    public function key(): string
    {
        return sprintf('%.2f,%.2f', $this->latitude, $this->longitude);
    }
}
