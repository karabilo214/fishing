<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Quota\Events;

use App\Shared\Contracts\Events\DomainEvent;
use Illuminate\Contracts\Events\ShouldDispatchAfterCommit;

final readonly class QuotaConsumed extends DomainEvent implements ShouldDispatchAfterCommit
{
    public function __construct(
        public string $reservationId,
        public string $operationId,
        public string $userId,
        public string $resource,
        public int $units,
    ) {
        parent::__construct();
    }
}
