<?php

declare(strict_types=1);

use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

function thermalPowerResponse(): array
{
    $raw = ['T2M' => ['C', 20], 'T2M_MIN' => ['C', 16], 'T2M_MAX' => ['C', 24], 'RH2M' => ['%', 70], 'WS10M' => ['m/s', 3], 'PS' => ['kPa', 101.325]];
    $parameters = [];
    $values = [];
    foreach ($raw as $key => [$unit, $value]) {
        $parameters[$key] = ['units' => $unit];
        for ($day = 1; $day <= 23; $day++) {
            $values[$key][sprintf('202506%02d', $day)] = $value;
        }
    }

    return ['header' => ['time_standard' => 'UTC', 'fill_value' => -999], 'parameters' => $parameters, 'properties' => ['parameter' => $values]];
}

beforeEach(function (): void {
    Carbon::setTestNow('2025-07-01T12:00:00Z');
});

afterEach(function (): void {
    Carbon::setTestNow();
});

it('returns a cached experimental surface estimate to a guest with honest validation', function (): void {
    Http::fake(['power.larc.nasa.gov/*' => Http::response(thermalPowerResponse())]);
    $fixture = json_decode(file_get_contents(base_path('tests/Fixtures/water-temperature-model.json')), true, 512, JSON_THROW_ON_ERROR);
    $response = $this->getJson('/api/v1/hydrology/water-temperature?lat=61.034&lon=25.021&kind=pond')->assertOk()
        ->assertJsonPath('data.method', 'modelled')->assertJsonPath('data.experimental', true)
        ->assertJsonPath('data.layer', 'surface_mixed')->assertJsonPath('data.date', '2025-07-01')
        ->assertJsonPath('data.radiation_method', 'fao56_from_daily_weather')
        ->assertJsonPath('data.weather_last_date', '2025-06-23')
        ->assertJsonPath('data.validation.small_pond_accuracy_validated', false)
        ->assertJsonPath('data.validation.validated_for_this_waterbody', false);
    expect($response->json('data.temperature_k'))->toEqualWithDelta($fixture['rolling']['expected_k'], 1e-9)
        ->and($response->json('data.validation.empirical_range_test_coverage'))->toBeLessThan(0.9);
    $this->getJson('/api/v1/hydrology/water-temperature?lat=61.041&lon=24.987&kind=lake')->assertOk();
    Http::assertSentCount(1);
    Http::assertSent(fn(HttpRequest $r): bool => (float) $r['latitude'] === 61.0 && (float) $r['longitude'] === 25.0 && (string) $r['end'] === '20250623');
    $journal = DB::table('provider_requests')->where('provider_id', 'nasa-power-thermal-forcing')->first();
    expect($journal)->not->toBeNull()
        ->and($journal->operation)->toBe('thermal_forcing');
});

it('keeps the marine branch unsupported', function (): void {
    Http::fake();
    foreach (['sea'] as $kind) {
        $this->getJson('/api/v1/hydrology/water-temperature?lat=61&lon=25&kind=' . $kind)->assertOk()
            ->assertJsonPath('data.temperature_k', null)->assertJsonPath('data.reason', 'waterbody_type_unsupported');
    }
    Http::assertNothingSent();
});

it('keeps missing inputs unknown and respects provider disablement', function (): void {
    $payload = thermalPowerResponse();
    $payload['properties']['parameter']['T2M']['20250610'] = -999;
    Http::fake(['power.larc.nasa.gov/*' => Http::response($payload)]);
    $this->getJson('/api/v1/hydrology/water-temperature?lat=61&lon=25&kind=lake')->assertOk()
        ->assertJsonPath('data.temperature_k', null)->assertJsonPath('data.reason', 'missing_forcing');
    DB::table('data_providers')->where('id', 'nasa-power-thermal-forcing')->update(['enabled' => false]);
    $this->getJson('/api/v1/hydrology/water-temperature?lat=62&lon=26&kind=lake')->assertOk()
        ->assertJsonPath('data.temperature_k', null)->assertJsonPath('data.reason', 'provider_unavailable');
    Http::assertSentCount(1);
});

it('rejects unexpected source units instead of treating air as water', function (): void {
    $payload = thermalPowerResponse();
    $payload['parameters']['T2M']['units'] = 'K';
    Http::fake(['power.larc.nasa.gov/*' => Http::response($payload)]);
    $this->getJson('/api/v1/hydrology/water-temperature?lat=61&lon=25&kind=lake')->assertOk()
        ->assertJsonPath('data.temperature_k', null)->assertJsonPath('data.reason', 'provider_unavailable');
});

it('validates public thermal requests', function (): void {
    $this->getJson('/api/v1/hydrology/water-temperature?lat=91&lon=25&kind=lake')->assertUnprocessable();
    $this->getJson('/api/v1/hydrology/water-temperature?lat=61&lon=25&kind=unknown')->assertUnprocessable();
});

it('uses a separate river profile and three day persistence without lake radiation', function (): void {
    $payload = thermalPowerResponse();
    foreach ($payload['properties']['parameter'] as &$series) {
        for ($day = 24; $day <= 27; $day++) {
            $series[sprintf('202506%02d', $day)] = reset($series);
        }
    }
    unset($series);
    Http::fake(['power.larc.nasa.gov/*' => Http::response($payload)]);
    $this->getJson('/api/v1/hydrology/water-temperature?lat=61&lon=25&kind=river')->assertOk()
        ->assertJsonPath('data.model_kind', 'river_weather_response')
        ->assertJsonPath('data.radiation_method', 'not_used')
        ->assertJsonPath('data.recent_forcing_method', 'persistence_3_days')
        ->assertJsonPath('data.weather_last_date', '2025-06-27')
        ->assertJsonPath('data.validation.flow_conditioned', false)
        ->assertJsonPath('data.sources.1.id', 'usgs-river-temperature')
        ->assertJsonPath('data.temperature_k', 295.50517712541347);
    Http::assertSent(fn(HttpRequest $r): bool => (string) $r['end'] === '20250627');
});

it('reports a separate possible-freezing state without inventing a water temperature', function (string $kind): void {
    $payload = thermalPowerResponse();
    foreach (['T2M' => -25, 'T2M_MIN' => -27, 'T2M_MAX' => -23, 'RH2M' => 70, 'WS10M' => 3, 'PS' => 101.325] as $field => $value) {
        for ($day = 1; $day <= 27; $day++) {
            $payload['properties']['parameter'][$field][sprintf('202506%02d', $day)] = $value;
        }
    }
    Http::fake(['power.larc.nasa.gov/*' => Http::response($payload)]);
    $this->getJson('/api/v1/hydrology/water-temperature?lat=48&lon=33.3&kind=' . $kind)->assertOk()
        ->assertJsonPath('data.temperature_k', null)->assertJsonPath('data.range_k', null)
        ->assertJsonPath('data.reason', 'outside_open_water_domain')->assertJsonPath('data.freezing_possible', true);
})->with(['river', 'lake']);
