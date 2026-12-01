<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

use App\Shared\Contracts\Quota\QuotaCharge;

/** Opt-in charging of one logical operation, irrespective of internal provider calls. */
interface QuotaOperationHandler extends OperationHandler
{
    /** Determined by trusted server policy, never a client-provided price. */
    public function quotaCharge(OperationContext $context): QuotaCharge;

    /**
     * Must validate before the operation can be committed. Failure releases the reservation.
     * @param array<string, mixed> $result
     * @return array<string, mixed>
     */
    public function validateResult(OperationContext $context, array $result): array;
}
