<?php

declare(strict_types=1);

namespace App\Modules\Quota\Domain;

use DateTimeImmutable;

final readonly class QuotaBalance
{
    public function __construct(
        public string $id,
        public string $resource,
        public int $limitUnits,
        public int $reservedUnits,
        public int $consumedUnits,
        public DateTimeImmutable $startsAt,
        public DateTimeImmutable $endsAt,
    ) {}

    public function availableUnits(): int
    {
        return $this->limitUnits - $this->reservedUnits - $this->consumedUnits;
    }
}
