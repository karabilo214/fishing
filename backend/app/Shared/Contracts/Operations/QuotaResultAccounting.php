<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

/** A validated cache hit can release its reservation rather than consuming a request unit. */
interface QuotaResultAccounting extends QuotaOperationHandler
{
    /** @param array<string, mixed> $result Validated, server-owned delivery result. */
    public function consumesQuota(OperationContext $context, array $result): bool;
}
