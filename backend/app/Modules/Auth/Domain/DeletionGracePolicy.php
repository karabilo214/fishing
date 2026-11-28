<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain;

use Carbon\CarbonImmutable;
use DateTimeImmutable;

/**
 * When a requested account deletion is carried out (decision of 28.11.2026, ADR-0005):
 *  - never had a subscription        → 14 days;
 *  - had a subscription in the past  → 30 days;
 *  - subscription is active          → at the end of the paid period, but not earlier than 30 days.
 * Signing in during this period cancels the deletion.
 */
final class DeletionGracePolicy
{
    public const int DAYS_WITHOUT_SUBSCRIPTION = 14;

    public const int DAYS_WITH_SUBSCRIPTION = 30;

    public static function scheduledFor(
        CarbonImmutable $requestedAt,
        bool $hadSubscription,
        ?DateTimeImmutable $activeUntil,
    ): CarbonImmutable {
        if ($activeUntil === null && ! $hadSubscription) {
            return $requestedAt->addDays(self::DAYS_WITHOUT_SUBSCRIPTION);
        }

        $minimum = $requestedAt->addDays(self::DAYS_WITH_SUBSCRIPTION);

        if ($activeUntil === null) {
            return $minimum;
        }

        $paidUntil = CarbonImmutable::instance($activeUntil);

        return $paidUntil->greaterThan($minimum) ? $paidUntil : $minimum;
    }
}
