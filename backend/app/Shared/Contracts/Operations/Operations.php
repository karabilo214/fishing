<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

use App\Shared\Infrastructure\Operations\Operation;

interface Operations
{
    /**
     * Records the operation and queues it. The caller answers 202 with the operation.
     *
     * @param  array<string, mixed>  $payload
     */
    public function start(string $userId, string $type, array $payload = []): Operation;
}
