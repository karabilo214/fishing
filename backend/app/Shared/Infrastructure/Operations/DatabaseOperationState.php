<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\OperationState;
use App\Shared\Contracts\Operations\OperationStatus;

final readonly class DatabaseOperationState implements OperationState
{
    public function forOwner(string $userId, string $operationId): ?OperationStatus
    {
        return Operation::query()->where('user_id', $userId)->find($operationId)?->status;
    }
}
