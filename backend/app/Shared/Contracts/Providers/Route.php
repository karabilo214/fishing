<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** A route in base units with its geometry. */
final readonly class Route
{
    /** @param list<GeoPoint> $path */
    public function __construct(public float $distanceM, public float $durationS, public array $path) {}
}
