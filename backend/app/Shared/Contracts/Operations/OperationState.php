<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

interface OperationState
{
    public function forOwner(string $userId, string $operationId): ?OperationStatus;
}
