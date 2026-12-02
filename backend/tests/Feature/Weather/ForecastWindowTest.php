<?php

declare(strict_types=1);

use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Infrastructure\Fmi\FmiOpenDataForecast;
use App\Modules\Weather\Infrastructure\MetNorway\MetNorwayLocationforecast;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Http;

beforeEach(function (): void {
    Carbon::setTestNow('2026-11-30T12:20:00Z');
    Http::preventStrayRequests();
    config(['services.met_norway.user_agent' => 'Test fixture', 'services.fmi_open_data.enabled' => false]);
    app()->forgetInstance(MetNorwayLocationforecast::class);
    app()->forgetInstance(FmiOpenDataForecast::class);
    app()->forgetInstance(WeatherService::class);
});

afterEach(function (): void {
    Carbon::setTestNow();
});

it('returns guest ForecastWindow with actual issue and empty distant dates', function (): void {
    Http::fake(['api.met.no/*' => Http::response(['properties' => [
        'meta' => ['updated_at' => '2026-11-30T09:30:00Z'],
        'timeseries' => [['time' => '2026-11-30T13:00:00Z', 'data' => ['instant' => ['details' => ['air_temperature' => 2.5]]]]],
    ]])]);
    $query = http_build_query(['lat' => 61, 'lon' => 25, 'start_at' => '2026-11-30T12:00:00Z', 'end_at' => '2026-12-30T12:00:00Z', 'timezone' => 'Europe/Helsinki']);
    $this->getJson('/api/v1/weather/forecast/window?' . $query)->assertOk()
        ->assertJsonPath('data.schema_version', 'forecast-window/v1')
        ->assertJsonPath('data.collected_at', '2026-11-30T12:20:00Z')
        ->assertJsonPath('data.providers.0.issued_at', '2026-11-30T09:30:00Z')
        ->assertJsonPath('data.availability', 'has_samples')
        ->assertJsonCount(1, 'data.days')
        ->assertJsonCount(1, 'data.missing_date_ranges');
});

it('validates ForecastWindow before contacting a provider', function (): void {
    $query = http_build_query(['lat' => 61, 'lon' => 25, 'start_at' => '2026-11-30', 'end_at' => '2026-12-01T00:00:00Z', 'timezone' => '+02:00']);
    $this->getJson('/api/v1/weather/forecast/window?' . $query)->assertStatus(422);
    Http::assertNothingSent();
});

it('does not relabel historical cached samples as part of a fresh ForecastWindow issue', function (): void {
    $fixture = static fn(string $sample, string $issue): array => ['properties' => [
        'meta' => ['updated_at' => $issue],
        'timeseries' => [['time' => $sample, 'data' => ['instant' => ['details' => ['air_temperature' => 2.5]]]]],
    ]];
    Http::fakeSequence('api.met.no/*')
        ->push($fixture('2026-11-30T12:00:00Z', '2026-11-30T09:30:00Z'), 200, ['Expires' => 'Mon, 30 Nov 2026 12:30:00 GMT'])
        ->push($fixture('2026-11-30T14:00:00Z', '2026-11-30T13:30:00Z'), 200);
    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk();
    Carbon::setTestNow('2026-11-30T14:20:00Z');
    $query = http_build_query(['lat' => 61, 'lon' => 25, 'start_at' => '2026-11-30T12:00:00Z', 'end_at' => '2026-11-30T16:00:00Z', 'timezone' => 'Europe/Helsinki']);
    $this->getJson('/api/v1/weather/forecast/window?' . $query)->assertOk()
        ->assertJsonCount(1, 'data.hours')
        ->assertJsonPath('data.hours.0.time', '2026-11-30T14:00:00Z')
        ->assertJsonPath('data.providers.0.issued_at', '2026-11-30T13:30:00Z')
        ->assertJsonPath('data.horizon.first_sample_at', '2026-11-30T14:00:00Z');
});
