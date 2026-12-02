<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

use App\Shared\Infrastructure\Operations\Operation;

interface Operations
{
    /** Existing owner-scoped request, including its persistent payload fingerprint. */
    public function findRequest(string $userId, string $type, string $idempotencyKey): ?Operation;

    /**
     * Records the operation and queues it. The caller answers 202 with the operation.
     *
     * A stable key is mandatory for quota-backed operations and survives cache loss.
     * @param  array<string, mixed>  $payload
     */
    public function start(string $userId, string $type, array $payload = [], ?string $idempotencyKey = null): Operation;
}
