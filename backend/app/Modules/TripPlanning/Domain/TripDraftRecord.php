<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Domain;

/** Saved account inputs; external source snapshots are intentionally independent. */
final readonly class TripDraftRecord
{
    /** @param array<string,mixed> $input */
    public function __construct(
        public string $id,
        public int $version,
        public array $input,
        public string $createdAt,
        public string $updatedAt,
    ) {}
}
