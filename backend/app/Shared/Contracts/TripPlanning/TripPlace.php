<?php

declare(strict_types=1);

namespace App\Shared\Contracts\TripPlanning;

use App\Shared\Contracts\Providers\GeoPoint;

final readonly class TripPlace
{
    public function __construct(
        public GeoPoint $point,
        public ?string $label,
        public ?string $timezoneId,
        public string $sourceId,
        public ?string $sourceRecordId,
        public string $attribution,
        public string $selection,
        public ?string $labelKind,
    ) {}
}
