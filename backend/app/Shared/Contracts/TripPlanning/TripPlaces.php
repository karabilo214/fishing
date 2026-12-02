<?php

declare(strict_types=1);

namespace App\Shared\Contracts\TripPlanning;

use App\Shared\Contracts\Providers\GeoPoint;

interface TripPlaces
{
    /** @return list<TripPlace> */
    public function search(string $text, ?string $language = null): array;

    /** @return list<TripPlace> */
    public function resolve(GeoPoint $point, ?string $language = null): array;
}
