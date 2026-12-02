<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Domain;

use App\Shared\Contracts\TripPlanning\TripPlace;

final readonly class TripPlaceCandidates
{
    /** @param list<TripPlace> $places */
    public function __construct(public array $places) {}
}
