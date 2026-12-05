<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use App\Shared\Contracts\Providers\GeoPoint;

final readonly class RecommendationWaterbody
{
    /** @param array<string, FactSection> $sections */
    public function __construct(public GeoPoint $location, public array $sections, public ?FactSection $photoSpecies = null) {}
}
