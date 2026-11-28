<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Billing;

use DateTimeImmutable;

/**
 * What other modules need to know about a user's subscriptions.
 * Implemented by the Billing module (phase 9); until then no user has subscriptions.
 */
interface SubscriptionHistory
{
    /**
     * Whether the user has ever had a paid subscription (current or past).
     */
    public function hadSubscription(string $userId): bool;

    /**
     * End of the currently paid period, or null if no subscription is active.
     */
    public function activeUntil(string $userId): ?DateTimeImmutable;

    /**
     * Turns off auto-renewal; access stays until the end of the paid period.
     */
    public function cancelAutoRenewal(string $userId): void;
}
