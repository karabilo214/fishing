<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Quota;

interface Quotas
{
    public function reserve(string $userId, string $operationId, QuotaCharge $charge): QuotaReservation;
    public function processing(string $userId, string $operationId): QuotaReservation;
    public function validated(string $userId, string $operationId): QuotaReservation;
    public function commit(string $userId, string $operationId): QuotaReservation;
    public function release(string $userId, string $operationId): QuotaReservation;
    public function reservation(string $userId, string $operationId): ?QuotaReservation;
}
