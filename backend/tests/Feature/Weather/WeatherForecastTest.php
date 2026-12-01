<?php

declare(strict_types=1);

use App\Modules\Weather\Application\WeatherAlerts;
use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Infrastructure\Fmi\FmiOpenDataForecast;
use App\Modules\Weather\Infrastructure\MetNorway\MetNorwayLocationforecast;
use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Sleep;

/** @return array<string, mixed> */
function metResponse(string $start = '2026-11-30T10:00:00Z', int $hours = 6, float $pressure = 1000.0): array
{
    $series = [];
    for ($i = 0; $i < $hours; $i++) {
        $series[] = [
            'time' => gmdate('Y-m-d\TH:i:s\Z', strtotime($start) + $i * 3600),
            'data' => [
                'instant' => ['details' => [
                    'air_temperature' => 2.5, 'air_pressure_at_sea_level' => $pressure + $i,
                    'wind_speed' => 4.0, 'wind_speed_of_gust' => 7.5, 'wind_from_direction' => 225.0,
                    'relative_humidity' => 81.0, 'cloud_area_fraction' => 50.0,
                ]],
                'next_1_hours' => ['summary' => ['symbol_code' => 'cloudy'], 'details' => ['precipitation_amount' => 0.4, 'probability_of_thunder' => 1.0]],
            ],
        ];
    }

    return ['type' => 'Feature', 'properties' => ['meta' => ['updated_at' => '2026-11-30T09:30:00Z'], 'timeseries' => $series]];
}

function configureMet(?string $agent = 'FishTactix/1.0 (+https://fishtactix.com)', bool $fmi = false): void
{
    config(['services.met_norway.user_agent' => $agent, 'services.fmi_open_data.enabled' => $fmi]);
    app()->forgetInstance(MetNorwayLocationforecast::class);
    app()->forgetInstance(FmiOpenDataForecast::class);
    app()->forgetInstance(WeatherService::class);
    app()->forgetInstance(WeatherAlerts::class);
}

beforeEach(function (): void {
    Carbon::setTestNow('2026-11-30T12:20:00Z');
});

afterEach(function (): void {
    Carbon::setTestNow();
});

it('returns a normalised forecast for guests with an identifying user agent and rounded coordinates', function (): void {
    configureMet();
    Http::fake(['api.met.no/*' => Http::response(metResponse(), 200, ['Expires' => now()->addMinutes(10)->toRfc7231String(), 'Last-Modified' => 'Mon, 30 Nov 2026 09:30:00 GMT'])]);

    $response = $this->getJson('/api/v1/weather/forecast?lat=61.123456&lon=24.987654');

    $response->assertOk()
        ->assertJsonPath('data.location.latitude', 61.12)
        ->assertJsonPath('data.location.longitude', 24.99)
        ->assertJsonPath('data.provider.licence', 'CC BY 4.0')
        ->assertJsonPath('data.current.time', '2026-11-30T12:00:00Z')
        ->assertJsonPath('data.current.symbol', 'cloudy');
    expect($response->json('data.current.air_temperature_k'))->toEqualWithDelta(275.65, 1e-9)
        ->and($response->json('data.current.sea_level_pressure_pa'))->toEqualWithDelta(100200.0, 1e-9)
        ->and($response->json('data.current.relative_humidity'))->toEqualWithDelta(0.81, 1e-9)
        ->and($response->json('data.current.precipitation_next_hour_m'))->toEqualWithDelta(0.0004, 1e-12)
        ->and($response->json('data.hours.0.kind'))->toBe('earlier_forecast');
    Http::assertSent(fn(HttpRequest $request): bool => $request->hasHeader('User-Agent', 'FishTactix/1.0 (+https://fishtactix.com)')
        && str_contains($request->url(), 'lat=61.12') && str_contains($request->url(), 'lon=24.99'));
});

it('reports pressure change only where both ends of the window exist', function (): void {
    configureMet();
    Http::fake(['api.met.no/*' => Http::response(metResponse('2026-11-30T09:00:00Z', 6), 200)]);

    $change = $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->json('data.pressure_change_pa');

    expect($change['3h'])->toEqualWithDelta(300.0, 1e-9)
        ->and($change['6h'])->toBeNull()
        ->and($change['48h'])->toBeNull();
});

it('keeps past hours from an earlier forecast in a serializing cache', function (): void {
    // Found on the emulator: cached hours came back as __PHP_Incomplete_Class once the
    // fresh forecast no longer contained them, and the forecast failed.
    configureMet();
    Http::fakeSequence('api.met.no/*')
        ->push(metResponse('2026-11-30T10:00:00Z', 6, 1000.0), 200, ['Expires' => now()->addMinutes(10)->toRfc7231String()])
        ->push(metResponse('2026-11-30T14:00:00Z', 6, 1010.0), 200, ['Expires' => now()->addHours(3)->toRfc7231String()]);

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk();
    Carbon::setTestNow('2026-11-30T14:20:00Z');
    $data = $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->json('data');

    expect($data['hours'][0]['time'])->toBe('2026-11-30T10:00:00Z')
        ->and($data['hours'][0]['kind'])->toBe('earlier_forecast')
        ->and($data['hours'][0]['air_temperature_k'])->toEqualWithDelta(275.65, 1e-9)
        // 14:00 now (1010 hPa) against 11:00 from the earlier forecast (1001 hPa).
        ->and($data['pressure_change_pa']['3h'])->toEqualWithDelta(900.0, 1e-9);
});

it('serves from cache until Expires and revalidates with If-Modified-Since', function (): void {
    configureMet();
    Http::fakeSequence('api.met.no/*')
        ->push(metResponse(), 200, ['Expires' => now()->addMinutes(10)->toRfc7231String(), 'Last-Modified' => 'Mon, 30 Nov 2026 09:30:00 GMT'])
        ->push('', 304, ['Expires' => now()->addMinutes(50)->toRfc7231String()]);

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk();
    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk();
    Http::assertSentCount(1);

    Carbon::setTestNow('2026-11-30T12:40:00Z');
    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->assertJsonPath('data.current.symbol', 'cloudy');
    Http::assertSentCount(2);
    Http::assertSent(fn(HttpRequest $request): bool => $request->hasHeader('If-Modified-Since', 'Mon, 30 Nov 2026 09:30:00 GMT'));
});

it('is unavailable until the terms are accepted and a user agent is configured', function (): void {
    configureMet(null);
    Http::fake();

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertStatus(503)->assertJsonPath('code', 'weather_not_configured');
    Http::assertNothingSent();
});

it('maps provider failures to a stable error code', function (): void {
    configureMet();
    Http::fake(['api.met.no/*' => Http::response('', 500)]);

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertStatus(503)->assertJsonPath('code', 'weather_provider_unavailable');
});

it('retries a transient MET failure once and journals both attempts', function (): void {
    configureMet();
    Sleep::fake();
    Http::fakeSequence('api.met.no/*')
        ->push('', 503)
        ->push(metResponse(), 200, ['Expires' => now()->addMinutes(10)->toRfc7231String()]);

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk();

    expect(DB::table('provider_requests')->orderBy('id')->pluck('outcome')->all())->toBe(['failure', 'success'])
        ->and(DB::table('provider_usage')->where('provider_id', 'met-norway-locationforecast-2.0')->value('requests'))->toBe(2);
});

it('does not retry a rejected request', function (): void {
    configureMet();
    Http::fake(['api.met.no/*' => Http::response('', 403)]);

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertStatus(503);
    Http::assertSentCount(1);
});

it('skips a provider disabled in the registry', function (): void {
    configureMet();
    Http::fake();
    DB::table('data_providers')->where('id', 'met-norway-locationforecast-2.0')->update(['enabled' => false]);

    $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertStatus(503)->assertJsonPath('code', 'weather_provider_unavailable');
    Http::assertNothingSent();
});

it('validates coordinates', function (): void {
    configureMet();
    $this->getJson('/api/v1/weather/forecast?lat=95&lon=25')->assertStatus(422);
});

it('computes astronomy locally without any provider', function (): void {
    configureMet(null);
    Http::fake();

    $data = $this->getJson('/api/v1/astronomy?lat=60.17&lon=24.94&date=2026-06-21')->assertOk()->json('data');

    expect($data['polar'])->toBeNull()
        ->and($data['day_length_s'])->toBeGreaterThan(18 * 3600)->toBeLessThan(19.5 * 3600)
        ->and($data['moon_phase'])->toBeString();
    Http::assertNothingSent();
});
