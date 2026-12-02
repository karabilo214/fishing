<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** A route in base units with its geometry. */
final readonly class Route
{
    /** @param list<GeoPoint> $path
     * @param array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null $geometry
     */
    public function __construct(public float $distanceM, public float $durationS, public array $path, public ?array $geometry = null, public ?int $credits = null, public ?string $geometryReason = null, public bool $impassable = false) {}
}
