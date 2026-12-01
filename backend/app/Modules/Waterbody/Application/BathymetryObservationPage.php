<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

final readonly class BathymetryObservationPage
{
    /** @param list<array<string, mixed>> $features */
    public function __construct(
        public string $waterbodyId,
        public array $features,
        public ?string $nextCursor,
        public int $withheldObservations,
        public bool $sourceEnabled = true,
    ) {}
}
