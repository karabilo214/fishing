<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Events\DomainEvent;
use App\Shared\Contracts\Operations\OperationStatus;

/**
 * Lets the notification module push the result to the device (spec §27: polling or push).
 */
final readonly class OperationFinished extends DomainEvent
{
    public function __construct(
        public string $operationId,
        public string $userId,
        public string $type,
        public OperationStatus $status,
    ) {
        parent::__construct();
    }
}
