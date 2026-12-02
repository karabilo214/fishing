<?php

declare(strict_types=1);

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\Forecast;
use App\Modules\Weather\Domain\ForecastWindow;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Weather\ForecastWindowRequest;

function windowFixture(array $times, string $start, string $end, string $zone = 'Europe/Berlin'): array
{
    $hours = array_map(fn(string $time) => new WeatherHour(new DateTimeImmutable($time), null, null, null, null, null, null, null, null, null, null), $times);
    $source = new ProviderForecast('fixture', 'licence', 'attribution', new DateTimeImmutable('2026-03-01T00:00:00Z'), null, $hours);
    $forecast = new Forecast(new Coordinates(50, 10), [$source], null, null, $hours, new DateTimeImmutable('2026-03-01T00:00:00Z'));
    return ForecastWindow::slice($forecast, new ForecastWindowRequest(new GeoPoint(50, 10), new DateTimeImmutable($start), new DateTimeImmutable($end), $zone), new DateTimeImmutable('2026-03-02T00:00:00Z'))->payload;
}

it('slices half open windows without inventing values or complete coverage', function (): void {
    $data = windowFixture(['2026-03-28T23:00:00Z', '2026-03-29T00:00:00Z', '2026-03-29T06:00:00Z'], '2026-03-29T00:00:00Z', '2026-03-29T06:00:00Z');
    expect($data['hours'])->toHaveCount(1)
        ->and($data['hours'][0]['air_temperature_k'])->toBeNull()
        ->and($data['days'][0]['availability'])->toBe('has_samples')
        ->and($data['providers'][0]['issued_at'])->toBe('2026-03-01T00:00:00Z')
        ->and($data['providers'][0]['expires_at'])->toBeNull()
        ->and($data['providers'][0]['cadence_seconds'])->toBe([3600, 21600])
        ->and($data['horizon']['last_sample_at'])->toBe('2026-03-29T06:00:00Z');
});

it('keeps DST calendar days at their real lengths', function (string $point, string $start, string $end, int $seconds): void {
    $data = windowFixture([$point], $start, $end);
    $day = $data['days'][0];
    expect(strtotime($day['day_end_at']) - strtotime($day['day_start_at']))->toBe($seconds);
})->with([
    ['2026-03-29T12:00:00Z', '2026-03-28T23:00:00Z', '2026-03-29T22:00:00Z', 23 * 3600],
    ['2026-10-25T12:00:00Z', '2026-10-24T22:00:00Z', '2026-10-25T23:00:00Z', 25 * 3600],
]);

it('compresses arbitrarily distant empty dates and preserves clipping', function (): void {
    $data = windowFixture([], '2026-01-01T12:00:00Z', '2226-01-01T12:00:00Z');
    expect($data['availability'])->toBe('no_samples')
        ->and($data['horizon']['first_sample_at'])->toBeNull()
        ->and($data['days'])->toBe([])
        ->and($data['missing_date_ranges'])->toHaveCount(1)
        ->and($data['missing_date_ranges'][0]['start_at'])->toBe('2026-01-01T12:00:00Z')
        ->and($data['missing_date_ranges'][0]['end_at'])->toBe('2226-01-01T12:00:00Z');
});

it('rejects ambiguous timestamps', function (string $value): void {
    expect(ForecastWindowRequest::parseUtc($value))->toBeNull();
})->with(['2026-03-01', '2026-03-01T00:00:00', '2026-03-01T00:00:00+02:00', '2026-02-30T00:00:00Z']);

it('distinguishes repeated destination local hours with their UTC offsets', function (): void {
    $data = windowFixture(['2026-10-25T00:00:00Z', '2026-10-25T01:00:00Z'], '2026-10-24T22:00:00Z', '2026-10-25T23:00:00Z');
    expect($data['hours'][0]['local_time'])->toBe('2026-10-25T02:00:00+02:00')
        ->and($data['hours'][1]['local_time'])->toBe('2026-10-25T02:00:00+01:00');
});

it('keeps Santiago midnight DST boundaries in both slicing and snapshot clipping', function (): void {
    $data = windowFixture(['2026-09-06T12:00:00Z'], '2026-09-06T04:00:00Z', '2026-09-09T03:00:00Z', 'America/Santiago');
    expect($data['days'][0]['day_start_at'])->toBe('2026-09-06T04:00:00Z')
        ->and($data['days'][0]['day_end_at'])->toBe('2026-09-07T03:00:00Z')
        ->and($data['missing_date_ranges'][0]['start_at'])->toBe('2026-09-07T03:00:00Z');
    $clipped = new App\Shared\Contracts\Weather\ForecastWindowResult($data)->clip(new ForecastWindowRequest(new GeoPoint(50, 10), new DateTimeImmutable('2026-09-06T06:00:00Z'), new DateTimeImmutable('2026-09-08T03:00:00Z'), 'America/Santiago'))->payload;
    expect($clipped['days'][0]['day_end_at'])->toBe('2026-09-07T03:00:00Z')
        ->and($clipped['missing_date_ranges'][0]['start_at'])->toBe('2026-09-07T03:00:00Z');
});
