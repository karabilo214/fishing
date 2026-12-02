<?php

declare(strict_types=1);

use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Recommendation\Application\DailyFactCollector;
use App\Modules\User\Domain\Models\Profile;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Modules\Weather\Application\WeatherSamples;
use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use App\Modules\Weather\Domain\WeatherProvider;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\Support\AiContractFixture;

beforeEach(function (): void {
    $line = json_encode(['type' => 'Feature', 'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'daily-facts', 'kind' => 'lake', 'country_code' => 'FI',
            'name' => 'Facts Lake', 'area_m2' => 150000.0, 'depth_avg_m' => 2.0, 'depth_avg_status' => 'modelled']], JSON_THROW_ON_ERROR);
    app(WaterbodyImporter::class)->import([$line]);
    $this->waterbodyId = WaterbodyId::for('hydrolakes-v10', 'daily-facts');
    $this->request = new DailyFactsRequest($this->waterbodyId, '2026-12-02', 'Europe/Helsinki', new DateTimeImmutable('2026-12-01T12:00:00Z'));
    config(['services.met_norway.user_agent' => null, 'services.fmi_open_data.enabled' => false]);
    DB::table('data_providers')->where('id', 'gbif-occurrences')->update(['enabled' => false]);
});

it('collects real database facts and preserves unknown legality, absence and modelled depth', function (): void {
    $facts = app(DailyFactCollector::class)->collect($this->request);
    expect($facts['schema'])->toBe('daily-recommendation-facts/v1')
        ->and($facts['sections']['waterbody']['data']['name'])->toBe('Facts Lake')
        ->and($facts['sections']['depths']['data'])->toMatchArray(['mode' => 'C', 'mean_depth_status' => 'modelled', 'deepest_measured_class_m' => null])
        ->and($facts['sections']['profile']['reason'])->toBe('guest')
        ->and($facts['sections']['weather']['reason'])->toBe('weather_not_configured')
        ->and($facts['sections']['regulations']['data'])->toBeNull()
        ->and($facts['sections']['species']['data']['status'])->toBe('unknown')
        ->and($facts['sections']['species']['data']['species'])->toBe([])
        ->and($facts['gaps'])->toContain('regulations', 'weather', 'species');
    Http::assertNothingSent();
});

it('uses only the requested owner preferences without identifiers or contacts', function (): void {
    $owner = User::factory()->create(['email' => 'owner@example.test']);
    $other = User::factory()->create(['email' => 'other@example.test']);
    event(new UserRegistered($owner->id, 'en'));
    event(new UserRegistered($other->id, 'en'));
    Profile::query()->findOrFail($owner->id)->update(['nickname' => 'PrivateOwner', 'fishing_methods' => ['spinning']]);
    Profile::query()->findOrFail($other->id)->update(['fishing_methods' => ['feeder']]);
    $request = new DailyFactsRequest($this->waterbodyId, '2026-12-02', 'Europe/Helsinki', $this->request->collectedAt, $owner->id);
    $facts = app(DailyFactCollector::class)->collect($request);
    expect($facts['sections']['profile']['data']['fishing_methods'])->toBe(['spinning']);
    $encoded = json_encode($facts, JSON_THROW_ON_ERROR);
    foreach (['PrivateOwner', 'owner@example.test', $owner->id, $other->id, 'public_id', 'password', 'token'] as $private) {
        expect($encoded)->not->toContain($private);
    }
});

it('filters UTC forecast hours by the local day without moving pressure dynamics to tomorrow', function (): void {
    $start = new DateTimeImmutable('2026-12-01T21:00:00Z');
    $hours = [];
    for ($i = 0; $i < 27; $i++) {
        $hours[] = new WeatherHour($start->modify('+' . $i . ' hours'), 275.15, 100000, 0.0, null, null, 0.8, 0.5, 0.0, null, 'cloudy');
    }
    $source = new ProviderForecast(
        'test-provider',
        'CC BY 4.0',
        'Test attribution',
        $this->request->collectedAt,
        new DateTimeImmutable('2026-12-01T11:00:00Z'),
        $hours,
    );
    $adapter = new class ($source) implements WeatherProvider {
        public function __construct(private ProviderForecast $source) {}
        public function id(): string
        {
            return 'met-norway-locationforecast-2.0';
        }
        public function enabled(): bool
        {
            return true;
        }
        public function forecast(Coordinates $at, float $timeoutSeconds = 10.0): ProviderForecast
        {
            return $this->source;
        }
    };
    $service = new WeatherService([$adapter], app(ProviderCalls::class), app(Cache::class), app(WeatherSamples::class));
    app()->instance(WeatherService::class, $service);
    $facts = app(DailyFactCollector::class)->collect($this->request);
    $weather = $facts['sections']['weather'];
    expect($weather['data']['hours'])->toHaveCount(24)
        ->and($weather['data']['hours'][0]['time'])->toBe('2026-12-01T22:00:00+00:00')
        ->and($weather['data']['hours'][23]['time'])->toBe('2026-12-02T21:00:00+00:00')
        ->and($weather['data']['hours'][0]['wind_speed_m_s'])->toBe(0.0)
        ->and($weather['data']['pressure_change_pa'])->toBeNull()
        ->and($weather['stale'])->toBeTrue()
        ->and($weather['sources'][0]['attribution'])->toBe('Test attribution');
    $beyond = new DailyFactsRequest($this->waterbodyId, '2026-12-15', 'Europe/Helsinki', $this->request->collectedAt);
    $missing = app(DailyFactCollector::class)->collect($beyond);
    expect($missing['sections']['weather']['reason'])->toBe('outside_forecast_coverage')
        ->and($missing['sections']['weather']['data']['hours'])->toBe([]);
    foreach ($facts['sections']['astronomy']['data']['solar_events'] as $event) {
        expect(new DateTimeImmutable($event['time']))->toBeGreaterThanOrEqual($this->request->start)->toBeLessThan($this->request->end);
    }
});

it('serves a structured local command and rejects missing timezone or waterbody', function (): void {
    expect(Artisan::call('recommendations:facts', ['waterbody' => $this->waterbodyId, 'date' => '2026-12-02', '--timezone' => 'Europe/Helsinki']))->toBe(0);
    expect(json_decode(Artisan::output(), true, 512, JSON_THROW_ON_ERROR)['sections']['waterbody']['data']['name'])->toBe('Facts Lake');
    expect(Artisan::call('recommendations:facts', ['waterbody' => $this->waterbodyId, 'date' => '2026-12-02']))->toBe(1);
    expect(Artisan::call('recommendations:facts', ['waterbody' => '11111111-1111-4111-8111-111111111111', 'date' => '2026-12-02', '--timezone' => 'UTC']))->toBe(1);
});


it('keeps local and profile facts when the configured weather provider fails', function (): void {
    config(['services.met_norway.user_agent' => 'FishTactix/1 (+https://fishtactix.com)']);
    Illuminate\Support\Sleep::fake();
    Http::fake(['api.met.no/*' => Http::response([], 503)]);
    $facts = app(DailyFactCollector::class)->collect($this->request);
    expect($facts['sections']['weather']['status'])->toBe('missing')
        ->and($facts['sections']['weather']['reason'])->toBe('weather_provider_unavailable')
        ->and($facts['sections']['waterbody']['data']['name'])->toBe('Facts Lake')
        ->and($facts['sections']['astronomy']['data']['moon_illuminated_fraction'])->toBeFloat();
});

it('fits collected database facts into the versioned AI input without replacing missing data', function (): void {
    $facts = app(DailyFactCollector::class)->collect($this->request);
    $input = AiContractFixture::input();
    $input['facts'] = $facts;
    $parsed = app(AiJsonContracts::class)->input(AiContractFixture::configuration(), AiContractFixture::json($input));
    expect($parsed->facts->waterbody_id)->toBe($this->waterbodyId)
        ->and($parsed->facts->sections->regulations->data)->toBeNull()
        ->and($parsed->facts->sections->depths->status)->toBe('partial')
        ->and($parsed->facts->sections->astronomy->sources[0]->id)->toBe('noaa-meeus-local-approximation');
    Http::assertNothingSent();
});

it('projects collected daily facts without catalogue identity or reclassifying modelled depths', function (): void {
    $input = AiContractFixture::input();
    $input['facts'] = app(DailyFactCollector::class)->collect($this->request);
    $parsed = app(AiJsonContracts::class)->input(AiContractFixture::configuration(), AiContractFixture::json($input));
    $wire = app(App\Modules\Ai\Application\Privacy\InputDisclosure::class)->prepare($parsed)->json;
    $data = json_decode($wire, true, flags: JSON_THROW_ON_ERROR);
    expect($wire)->not->toContain($this->waterbodyId, 'Facts Lake', 'record_id', 'hydrolakes-v10')
        ->and($data['facts']['sections']['depths']['data']['mean_depth_status'])->toBe('modelled')
        ->and($data['facts']['sections']['depths']['data']['mode'])->toBe('C')
        ->and($data['facts']['period'])->toBe($input['facts']['period']);
});
