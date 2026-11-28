<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Billing;

use App\Shared\Contracts\Billing\SubscriptionHistory;
use DateTimeImmutable;

/**
 * Default until the Billing module exists (phase 9): nobody has subscriptions.
 */
final readonly class NoSubscriptionHistory implements SubscriptionHistory
{
    public function hadSubscription(string $userId): bool
    {
        return false;
    }

    public function activeUntil(string $userId): ?DateTimeImmutable
    {
        return null;
    }

    public function cancelAutoRenewal(string $userId): void {}
}
