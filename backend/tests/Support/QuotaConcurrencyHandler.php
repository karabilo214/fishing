<?php

declare(strict_types=1);

namespace Tests\Support;

use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Quota\QuotaCharge;

final class QuotaConcurrencyHandler implements QuotaOperationHandler
{
    public function type(): string
    {
        return 'test.quota-start';
    }
    public function queue(): string
    {
        return 'default';
    }
    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge('test.race', 1);
    }
    public function handle(OperationContext $context): array
    {
        return ['accepted' => true];
    }
    public function validateResult(OperationContext $context, array $result): array
    {
        return $result;
    }
}
