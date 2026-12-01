<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Quota;

final readonly class QuotaReservation
{
    public function __construct(
        public string $id,
        public string $balanceId,
        public string $operationId,
        public string $resource,
        public int $units,
        public QuotaState $state,
    ) {}
}
