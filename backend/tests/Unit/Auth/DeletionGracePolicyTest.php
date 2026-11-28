<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\DeletionGracePolicy;
use Carbon\CarbonImmutable;

$now = CarbonImmutable::parse('2026-12-01T10:00:00Z');

it('computes the deletion date', function (bool $hadSubscription, ?string $activeUntil, string $expected) use ($now): void {
    $scheduled = DeletionGracePolicy::scheduledFor(
        $now,
        $hadSubscription,
        $activeUntil !== null ? CarbonImmutable::parse($activeUntil) : null,
    );

    expect($scheduled->toAtomString())->toBe(CarbonImmutable::parse($expected)->toAtomString());
})->with([
    'never subscribed: 14 days' => [false, null, '2026-12-15T10:00:00Z'],
    'subscribed in the past: 30 days' => [true, null, '2026-12-31T10:00:00Z'],
    'active, ends in 10 days: still 30 days' => [true, '2026-12-11T00:00:00Z', '2026-12-31T10:00:00Z'],
    'active, ends in 45 days: end of the paid period' => [true, '2027-01-15T00:00:00Z', '2027-01-15T00:00:00Z'],
]);
