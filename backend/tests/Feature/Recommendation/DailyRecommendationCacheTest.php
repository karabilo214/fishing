<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Recommendation\Application\Cache\DailyRecommendationCache;
use App\Modules\Recommendation\Domain\Cache\SelectedFishingPoint;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    $this->owner = User::factory()->create();
    app(WaterbodyImporter::class)->import([json_encode(['type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'cache-test', 'kind' => 'lake', 'country_code' => 'FI', 'area_m2' => 150000]], JSON_THROW_ON_ERROR)]);
    $this->context = new OperationContext((string) Str::uuid(), $this->owner->id, []);
    $this->configuration = Fixture::configuration(output: 'ai-output/v2');
    $this->input = Fixture::input();
    $this->input['facts']['waterbody_id'] = WaterbodyId::for('hydrolakes-v10', 'cache-test');
    $this->input['facts']['date'] = '2026-12-01';
    $this->input['facts']['timezone'] = 'UTC';
    $this->input['facts']['period'] = ['start' => '2026-12-01T00:00:00+00:00', 'end_exclusive' => '2026-12-02T00:00:00+00:00'];
    $this->input['facts']['sections']['weather'] = [
        'status' => 'available', 'reason' => null, 'stale' => false, 'expires_at' => '2026-12-01T13:00:00Z',
        'sources' => [['id' => 'cache-weather', 'updated_at' => '2026-12-01T11:00:00Z', 'expires_at' => '2026-12-01T13:00:00Z']],
        'data' => ['hours' => [['time' => '2026-12-01T12:00:00+00:00', 'kind' => 'forecast', 'air_temperature_k' => 275.15,
            'sea_level_pressure_pa' => 100000, 'wind_speed_m_s' => 0, 'wind_gust_m_s' => null, 'wind_direction_deg' => 90,
            'relative_humidity' => 0.7, 'cloud_cover' => 0.2, 'precipitation_next_hour_m' => 0,
            'thunder_probability' => null, 'symbol' => 'cloudy', 'sources' => ['cache-weather'], 'spread' => []]],
            'pressure_change_pa' => ['3' => 0], 'pressure_change_at' => '2026-12-01T12:00:00Z'],
    ];
    $this->output = Fixture::output();
    $this->output['schema_version'] = 'ai-output/v2';
    $this->output['valid_until'] = '2026-12-01T12:30:00Z';
    $this->output['fact_claims'] = [['id' => 'temperature', 'section' => 'weather', 'path' => '/hours/0/air_temperature_k', 'value' => 275.15, 'source_ids' => ['cache-weather']]];
    $this->output['recommendations'][0]['source_ids'] = ['cache-weather'];
    $this->output['recommendations'][0]['fact_claim_ids'] = ['temperature'];
    $this->cache = app(DailyRecommendationCache::class);
    $this->store = fn(?SelectedFishingPoint $point = null): bool => $this->cache->store($this->configuration, $this->context, Fixture::json($this->input), Fixture::json($this->output), $point);
    $this->read = fn(?SelectedFishingPoint $point = null) => $this->cache->read($this->configuration, $this->context, Fixture::json($this->input), $point);
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('reuses an answer across operations and harmless download metadata changes without any provider call', function (): void {
    expect(($this->read)())->toBeNull()->and(($this->store)())->toBeTrue();
    $this->context = new OperationContext((string) Str::uuid(), $this->owner->id, []);
    $this->input['facts']['collected_at'] = '2026-12-01T12:00:01Z';
    $this->input['facts']['sections']['weather']['sources'][0]['updated_at'] = '2026-12-01T12:00:01Z';
    $this->input['facts']['sections']['weather']['sources'][0]['expires_at'] = '2026-12-01T14:00:00Z';
    $this->input['facts']['sections']['weather']['expires_at'] = '2026-12-01T14:00:00Z';
    $this->input['facts']['sections']['weather']['data']['hours'][0]['kind'] = 'earlier_forecast';
    $this->input['facts']['sections']['weather']['data']['pressure_change_at'] = '2026-12-01T13:00:00Z';
    CarbonImmutable::setTestNow('2026-12-01T12:00:01Z');
    $checked = ($this->read)();
    expect($checked)->not->toBeNull()->and($checked->inputSha256)->toBe(hash('sha256', Fixture::json($this->input)))
        ->and($checked->warnings)->toContain('ai_interpretation_not_guaranteed', 'legality_unconfirmed');
    Http::assertNothingSent();
});

it('invalidates any changed weather value without a numeric tolerance', function (string $field, mixed $changed): void {
    expect(($this->store)())->toBeTrue();
    $this->input['facts']['sections']['weather']['data']['hours'][0][$field] = $changed;
    expect(($this->read)())->toBeNull();
})->with([
    ['air_temperature_k', 275.150001], ['sea_level_pressure_pa', 100001], ['wind_speed_m_s', 0.000001],
    ['wind_gust_m_s', 0], ['wind_direction_deg', 91], ['relative_humidity', 0.71], ['cloud_cover', 0.21],
    ['precipitation_next_hour_m', 0.000001], ['thunder_probability', 0], ['symbol', 'rain'],
]);

it('separates owners, chosen points, waterbodies, languages, periods and exact model versions', function (Closure $change): void {
    expect(($this->store)(new SelectedFishingPoint(61, 24)))->toBeTrue();
    $point = new SelectedFishingPoint(61, 24);
    $change($this, $point);
    expect(($this->read)($point))->toBeNull();
})->with([
    'owner' => [function ($t, &$point): void {
        $t->context = new OperationContext((string) Str::uuid(), User::factory()->create()->id, []);
    }],
    'point' => [function ($t, &$point): void {
        $point = new SelectedFishingPoint(61.0000001, 24);
    }],
    'waterbody' => [function ($t, &$point): void {
        $t->input['facts']['waterbody_id'] = (string) Str::uuid();
    }],
    'language' => [function ($t, &$point): void {
        $t->input['language'] = 'ru';
    }],
    'period' => [function ($t, &$point): void {
        $t->input['facts']['date'] = '2026-12-02';
        $t->input['facts']['period'] = ['start' => '2026-12-02T00:00:00+00:00', 'end_exclusive' => '2026-12-03T00:00:00+00:00'];
    }],
    'configuration' => [function ($t, &$point): void {
        $t->configuration = new AiTaskConfiguration(...[...get_object_vars($t->configuration), 'version' => 'fixture/v2']);
    }],
]);

it('does not extend a cached answer when a newer forecast extends source validity', function (): void {
    expect(($this->store)())->toBeTrue();
    $this->input['facts']['sections']['weather']['expires_at'] = '2026-12-01T14:00:00Z';
    CarbonImmutable::setTestNow('2026-12-01T12:30:00Z');
    expect(($this->read)())->toBeNull();
});

it('rechecks shortened and unknown source validity even when weather values are unchanged', function (?string $expiry): void {
    expect(($this->store)())->toBeTrue();
    $this->input['facts']['sections']['weather']['sources'][0]['expires_at'] = $expiry;
    expect(($this->read)())->toBeNull();
})->with(['2026-12-01T11:59:00Z', null]);

it('does not reuse an answer after the account is blocked', function (): void {
    expect(($this->store)())->toBeTrue();
    $this->owner->blocked_at = CarbonImmutable::now();
    $this->owner->save();
    expect(($this->read)())->toBeNull();
});

it('refuses invalid answers and does not invent a validity period', function (): void {
    $this->output['fact_claims'][0]['value'] = 300;
    expect(fn() => ($this->store)())->toThrow(AiResponseRejected::class);
    expect(($this->read)())->toBeNull();
    $this->output['fact_claims'][0]['value'] = 275.15;
    $this->output['valid_until'] = null;
    expect(($this->store)())->toBeFalse()->and(($this->read)())->toBeNull();
});

it('stores only authenticated ciphertext with opaque keys and safely drops corrupted cache entries', function (): void {
    expect(($this->store)(new SelectedFishingPoint(61.123456, 24.654321)))->toBeTrue();
    $entries = Cache::store()->getStore()->all();
    $key = array_key_first(array_filter($entries, static fn($entry, $key): bool => str_starts_with($key, 'recommendations:daily:v1:'), ARRAY_FILTER_USE_BOTH));
    expect($key)->not->toBeNull();
    $raw = Cache::get($key);
    foreach ([$this->owner->id, '61.123456', '24.654321', 'cache-weather', 'Check local rules'] as $private) {
        expect($key . $raw)->not->toContain($private);
    }
    Cache::put($key, 'corrupted', 60);
    expect(($this->read)(new SelectedFishingPoint(61.123456, 24.654321)))->toBeNull()->and(Cache::get($key))->toBeNull();
});

it('normalizes object order and numeric JSON spelling while retaining unknown versus zero', function (): void {
    expect(($this->store)())->toBeTrue();
    $this->input['facts']['sections'] = array_reverse($this->input['facts']['sections'], true);
    $this->input['facts']['sections']['weather']['data']['hours'][0]['wind_speed_m_s'] = 0.0;
    expect(($this->read)())->not->toBeNull();
    $this->input['facts']['sections']['weather']['data']['hours'][0]['wind_speed_m_s'] = null;
    expect(($this->read)())->toBeNull();
});

it('rejects invalid explicitly chosen points without interpreting a GPS radius', function (float $latitude, float $longitude): void {
    expect(fn() => new SelectedFishingPoint($latitude, $longitude))->toThrow(InvalidArgumentException::class);
})->with([[NAN, 24], [61, INF], [91, 24], [61, 181]]);


it('invalidates changed pressure dynamics, hourly coverage and official warnings', function (Closure $change): void {
    expect(($this->store)())->toBeTrue();
    $change($this);
    expect(($this->read)())->toBeNull();
})->with([
    'pressure' => [function ($t): void {
        $t->input['facts']['sections']['weather']['data']['pressure_change_pa']['3'] = 1;
    }],
    'coverage' => [function ($t): void {
        $t->input['facts']['sections']['weather']['data']['hours'] = [];
    }],
    'warning' => [function ($t): void {
        $t->input['facts']['sections']['weather_alerts'] = [
            'status' => 'partial', 'reason' => 'feed_freshness_unverified', 'data' => ['alerts' => [['event' => 'wind', 'severity' => 'Severe']]],
            'sources' => [], 'expires_at' => null, 'stale' => false,
        ];
        $t->input['facts']['gaps'][] = 'weather_alerts';
    }],
]);

it('does not cache unavailable responses or weather with unknown expiry', function (): void {
    $this->output['status'] = 'unavailable';
    $this->output['data_quality'] = 'insufficient';
    $this->output['recommendations'] = [];
    $this->output['fact_claims'] = [];
    expect(($this->store)())->toBeFalse();
    $this->output['status'] = 'partial';
    $this->input['facts']['sections']['weather']['expires_at'] = null;
    expect(($this->store)())->toBeFalse();
});
