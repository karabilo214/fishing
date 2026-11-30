<?php

declare(strict_types=1);

use App\Modules\Weather\Domain\Astronomy;
use App\Modules\Weather\Domain\PressureTendency;
use App\Modules\Weather\Domain\WeatherHour;

it('matches known lunar phases', function (): void {
    expect(Astronomy::moonPhase(new DateTimeImmutable('2024-01-25T17:54:00Z'))['illuminated_fraction'])->toBeGreaterThan(0.99)
        ->and(Astronomy::moonPhase(new DateTimeImmutable('2024-01-11T11:57:00Z'))['illuminated_fraction'])->toBeLessThan(0.01)
        ->and(Astronomy::moonPhase(new DateTimeImmutable('2024-01-25T17:54:00Z'))['phase'])->toBe('full_moon');
});

it('gives about twelve hours of daylight at the equator on the equinox', function (): void {
    $day = Astronomy::day(new DateTimeImmutable('2024-03-20'), 0.0, 0.0);
    expect($day['day_length_s'] / 3600)->toEqualWithDelta(12.1, 0.15)
        ->and($day['sunrise'])->toStartWith('2024-03-20T06:');
});

it('reports polar day and night explicitly', function (): void {
    expect(Astronomy::day(new DateTimeImmutable('2024-06-21'), 80.0, 15.0)['polar'])->toBe('polar_day')
        ->and(Astronomy::day(new DateTimeImmutable('2024-12-21'), 80.0, 15.0)['day_length_s'])->toBe(0.0);
});

it('computes solar elevation', function (): void {
    expect(Astronomy::solarElevation(new DateTimeImmutable('2024-03-20T12:07:00Z'), 0.0, 0.0))->toBeGreaterThan(88.0)
        ->and(Astronomy::solarElevation(new DateTimeImmutable('2024-01-01T22:00:00Z'), 60.17, 24.94))->toBeLessThan(-40.0);
});

it('does not interpolate pressure change across missing hours', function (): void {
    $hour = static fn(string $time, ?float $p): WeatherHour => new WeatherHour(new DateTimeImmutable($time), null, $p, null, null, null, null, null, null, null, null);
    $hours = [$hour('2026-11-30T00:00:00Z', 100000.0), $hour('2026-11-30T09:00:00Z', null), $hour('2026-11-30T12:00:00Z', 100300.0)];

    $change = PressureTendency::at($hours, new DateTimeImmutable('2026-11-30T12:00:00Z'));

    expect($change['12h'])->toEqualWithDelta(300.0, 1e-9)->and($change['3h'])->toBeNull();
});
