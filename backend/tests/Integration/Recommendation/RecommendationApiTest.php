<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Modules\Recommendation\Application\DailyRecommendationHandler;
use App\Modules\Recommendation\Domain\Models\DailyRecommendationInput;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Modules\Weather\Application\Facts\WeatherRecommendationFacts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture as GatewayFixture;

final class RecommendationApiWeather implements DailyFactSource
{
    /** @var list<GeoPoint> */
    public array $locations = [];
    public float $wind = 1.0;
    public string $expiresAt = '2026-12-01T13:00:00Z';
    public function collect(DailyFactsRequest $request, GeoPoint $location): array
    {
        $this->locations[] = $location;
        return ['weather' => FactSection::known(
            ['hours' => [['time' => '2026-12-01T12:00:00+00:00', 'kind' => 'forecast',
                'air_temperature_k' => 275.15, 'sea_level_pressure_pa' => 100000.0, 'wind_speed_m_s' => $this->wind,
                'wind_gust_m_s' => null, 'wind_direction_deg' => 90.0, 'relative_humidity' => 0.7, 'cloud_cover' => 0.2,
                'precipitation_next_hour_m' => 0.0, 'thunder_probability' => null, 'symbol' => 'cloudy', 'sources' => ['fixture-weather'], 'spread' => []]],
                'pressure_change_pa' => null, 'pressure_change_at' => null, 'location_precision_deg' => 0.01],
            [['id' => 'fixture-weather', 'expires_at' => $this->expiresAt]],
            new DateTimeImmutable($this->expiresAt),
        ),
            'weather_alerts' => FactSection::missing('fixture_unavailable'), 'astronomy' => FactSection::missing('fixture_unavailable')];
    }
}

/** @return array<string, mixed> */
function recommendationPointPolicy(): array
{
    $manifest = GatewayFixture::manifest(AiTaskType::DailyRecommendation);
    foreach ($manifest['tasks'] as &$task) {
        $task['version'] .= '-point';
        $task['input_contract_version'] = 'ai-daily-point-input/v1';
    }
    unset($task);
    GatewayFixture::register($manifest);
    return ['primary_version' => 'primary/v1-point', 'fallback_version' => 'fallback/v1-point', ...array_diff_key(GatewayFixture::policy(), ['primary_version' => true, 'fallback_version' => true])];
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    Queue::fake();
    DB::table('data_providers')->where('id', 'gbif-occurrences')->update(['enabled' => false]);
    GatewayFixture::register(GatewayFixture::manifest(AiTaskType::DailyRecommendation));
    config(['ai.routes.DAILY_RECOMMENDATION' => GatewayFixture::policy(), 'recommendation.generation_enabled' => true]);
    $this->owner = User::factory()->create();
    $this->headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $this->owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $this->key = (string) Str::uuid();
    $this->headers['Idempotency-Key'] = $this->key;
    $this->weather = new RecommendationApiWeather();
    app()->instance(WeatherRecommendationFacts::class, $this->weather);
    app(WaterbodyImporter::class)->import([json_encode(['type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'recommendation-api', 'kind' => 'lake', 'country_code' => 'FI', 'area_m2' => 150000]], JSON_THROW_ON_ERROR)]);
    $this->scope = ['waterbody_id' => WaterbodyId::for('hydrolakes-v10', 'recommendation-api'), 'date' => '2026-12-01', 'timezone' => 'UTC', 'language' => 'uk'];
    $this->invalid = false;
    $this->failPrimary = false;
    $this->reply = function (AiModelCall $call): AiModelReply {
        $input = json_decode($call->inputJson, true, flags: JSON_THROW_ON_ERROR);
        $output = Fixture::output();
        $output['schema_version'] = 'ai-output/v2';
        $output['fact_claims'] = [];
        $output['recommendations'][0]['fact_claim_ids'] = [];
        $output['missing_data'] = $input['facts']['gaps'];
        $output['valid_until'] = '2026-12-01T12:30:00Z';
        if ($this->invalid) {
            $output['recommendations'][0]['source_ids'] = ['invented-source'];
        }
        return new AiModelReply(Fixture::json($output));
    };
    $this->primary = new AiGatewayAdapter('fixture-primary', function (AiModelCall $call): AiModelReply {
        if ($this->failPrimary) {
            throw new App\Shared\Contracts\Ai\AiCallFailure();
        }
        return ($this->reply)($call);
    });
    $this->fallback = new AiGatewayAdapter('fixture-fallback', $this->reply);
    app()->instance(ModelAdapters::class, new ModelAdapters([$this->primary, $this->fallback]));
    $this->quotas = app(QuotaService::class);
    $this->quotas->allocate(
        (string) Str::uuid(),
        $this->owner->id,
        DailyRecommendationHandler::TYPE,
        5,
        new DateTimeImmutable('2026-12-01Z'),
        new DateTimeImmutable('2026-12-02Z'),
    );
    $this->url = '/api/v1/recommendations?' . http_build_query($this->scope);
    $this->start = fn(array $headers = []) => $this->postJson('/api/v1/recommendations/generate', $this->scope, [...$this->headers, ...$headers]);
    $this->run = function (string $id): Operation {
        (new RunOperation($id))->handle(app(OperationService::class));
        return Operation::query()->findOrFail($id);
    };
});

afterEach(function (): void {
    Operation::flushEventListeners();
    CarbonImmutable::setTestNow();
});

it('reads an empty cache without creating operations or spending quota', function (): void {
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data', null);
    expect(Operation::query()->count())->toBe(0)->and(DB::table('quota_reservations')->count())->toBe(0);
    Http::assertNothingSent();
});

it('generates through the real gateway and quota lifecycle, then serves free cache hits', function (): void {
    $response = ($this->start)()->assertAccepted();
    $id = $response->json('data.id');
    $response->assertHeader('Location', '/api/v1/operations/' . $id);
    Queue::assertPushed(RunOperation::class, fn($job): bool => $job->queue === 'ai');
    $storedInput = DB::table('daily_recommendation_inputs')->where('operation_id', $id)->value('input_json');
    expect($storedInput)->not->toContain('air_temperature_k', $this->owner->id);
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Succeeded)->and($finished->result['quota_units'])->toBe(1)
        ->and($this->primary->calls)->toHaveCount(1)->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Committed);
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data.cached', true)->assertJsonPath('data.regulations', 'unknown');
    ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertOk()->assertJsonPath('data.quota_units', 0);
    expect(Operation::query()->count())->toBe(1)->and($this->quotas->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(1);
    Http::assertNothingSent();
});

it('releases a second queued reservation when the first operation has populated the cache', function (): void {
    $first = ($this->start)()->assertAccepted()->json('data.id');
    $second = ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertAccepted()->json('data.id');
    ($this->run)($first);
    $finished = ($this->run)($second);
    expect($finished->status)->toBe(OperationStatus::Succeeded)->and($finished->result['quota_units'])->toBe(0)
        ->and($finished->result['cached'])->toBeTrue()->and($this->primary->calls)->toHaveCount(1)
        ->and($this->quotas->reservation($this->owner->id, $second)->state)->toBe(QuotaState::Released);
});

it('keeps durable idempotency after cache loss, source changes and configuration deactivation', function (): void {
    $first = ($this->start)()->assertAccepted()->json('data.id');
    ($this->run)($first);
    Cache::flush();
    $this->weather->wind = 2;
    config(['recommendation.generation_enabled' => false, 'ai.routes' => []]);
    ($this->start)()->assertAccepted()->assertJsonPath('data.id', $first);
    expect($this->primary->calls)->toHaveCount(1)->and(Operation::query()->count())->toBe(1);
    Cache::flush();
    $this->scope['language'] = 'ru';
    ($this->start)()->assertUnprocessable()->assertJsonPath('code', 'idempotency_key_reused');
});

it('does not regenerate on GET when weather changes', function (): void {
    ($this->run)(($this->start)()->assertAccepted()->json('data.id'));
    $this->weather->wind += 0.000001;
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data', null);
    expect($this->primary->calls)->toHaveCount(1)->and(Operation::query()->count())->toBe(1);
});

it('reuses the immutable input and consumes once after final operation storage fails', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $input = DailyRecommendationInput::query()->findOrFail($id)->input_json;
    $failOnce = true;
    Operation::saving(function (Operation $row) use ($id, &$failOnce): void {
        if ($row->id === $id && $row->status === OperationStatus::Succeeded && $failOnce) {
            $failOnce = false;
            throw new RuntimeException('Fixture storage failure.');
        }
    });
    expect(fn() => ($this->run)($id))->toThrow(RuntimeException::class);
    $this->weather->wind = 9;
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Succeeded)->and($finished->result['quota_units'])->toBe(1)
        ->and($this->primary->calls)->toHaveCount(1)->and(DailyRecommendationInput::query()->findOrFail($id)->input_json)->toBe($input)
        ->and($this->quotas->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(1);
});

it('isolates owner results and rejects generation with no active quota', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    ($this->run)($id);
    $other = User::factory()->create();
    $headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device('Other')])->json('data.access_token'));
    $this->getJson($this->url, $headers)->assertOk()->assertJsonPath('data', null);
    $this->getJson('/api/v1/operations/' . $id, $headers)->assertNotFound();
    $this->postJson('/api/v1/recommendations/generate', $this->scope, [...$headers, 'Idempotency-Key' => (string) Str::uuid()])->assertTooManyRequests()->assertJsonPath('code', 'quota_exhausted');
    expect(Operation::query()->count())->toBe(1);
});

it('requires authentication and a valid idempotency key', function (): void {
    $this->getJson($this->url)->assertUnauthorized();
    $this->postJson('/api/v1/recommendations/generate', $this->scope, $this->headers)->assertAccepted();
    $headers = $this->headers;
    unset($headers['Idempotency-Key']);
    $this->postJson('/api/v1/recommendations/generate', $this->scope, $headers)->assertBadRequest()->assertJsonPath('code', 'idempotency_key_required');
});

it('validates scope and rejects caller-provided facts, identity and cost', function (string $field, mixed $value): void {
    $this->scope[$field] = $value;
    ($this->start)()->assertUnprocessable();
    expect(Operation::query()->count())->toBe(0);
})->with([['date', '2026-02-30'], ['timezone', '+03:00'], ['language', 'xx'], ['waterbody_id', 'bad'],
    ['user_id', 'foreign-owner'], ['facts', ['weather' => 'invented']], ['units', 0], ['point', ['lat' => 61, 'lon' => 24]]]);

it('returns controlled unavailability while generation is disabled', function (): void {
    config(['recommendation.generation_enabled' => false]);
    ($this->start)()->assertServiceUnavailable()->assertJsonPath('code', 'ai_provider_unavailable');
    expect(Operation::query()->count())->toBe(0);
});


it('rejects unsupported answers without publishing them or consuming quota', function (): void {
    $this->invalid = true;
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Failed)->and($finished->result)->toBeNull()
        ->and($finished->error['code'])->toBe('ai_provider_unavailable')
        ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data', null);
});

it('uses fallback inside one operation and reuses its exact configured cache on GET', function (): void {
    $this->failPrimary = true;
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Succeeded)->and($finished->result['task_version'])->toBe('fallback/v1')
        ->and($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(1)
        ->and($this->quotas->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(1);
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data.task_version', 'fallback/v1');
});

it('honours the monetary budget before any model call and releases the request reservation', function (): void {
    config(['ai.budget.daily' => '0']);
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Failed)->and($finished->error['code'])->toBe('ai_budget_unavailable')
        ->and($this->primary->calls)->toHaveCount(0)->and($this->fallback->calls)->toHaveCount(0)
        ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
});

it('keeps an expired answer out of the current read endpoint without another model call', function (): void {
    ($this->run)(($this->start)()->assertAccepted()->json('data.id'));
    CarbonImmutable::setTestNow('2026-12-01T12:30:00Z');
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data', null);
    expect($this->primary->calls)->toHaveCount(1);
});

it('rejects a non-existent waterbody before recording or reserving an operation', function (): void {
    $this->scope['waterbody_id'] = (string) Str::uuid();
    ($this->start)()->assertNotFound();
    expect(Operation::query()->count())->toBe(0)->and(DB::table('quota_reservations')->count())->toBe(0);
});


it('does not send a queued snapshot whose known source validity expired while waiting', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    CarbonImmutable::setTestNow('2026-12-01T13:00:00Z');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Failed)->and($this->primary->calls)->toHaveCount(0)
        ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
});

it('rejects a parallel context before spending money and releases its reservation', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $operation = Operation::query()->findOrFail($id);
    $lock = 'daily-recommendation:' . strtolower($this->owner->id) . ':' . hash('sha256', json_encode($operation->payload, JSON_THROW_ON_ERROR));
    $name = 'recommendation-lock-fixture';
    config(['database.connections.' . $name => DB::connection()->getConfig()]);
    $other = DB::connection($name);
    $other->selectOne('SELECT pg_advisory_lock(hashtextextended(?, 3))', [$lock]);
    try {
        $finished = ($this->run)($id);
        expect($finished->status)->toBe(OperationStatus::Failed)->and($finished->error['code'])->toBe('ai_request_busy')
            ->and($this->primary->calls)->toHaveCount(0)
            ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
    } finally {
        $other->selectOne('SELECT pg_advisory_unlock(hashtextextended(?, 3))', [$lock]);
        DB::purge($name);
    }
});


it('delivers the effective cache bound separately from a longer model validity', function (): void {
    $this->weather->expiresAt = '2026-12-01T12:20:00Z';
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->result['cache_valid_until'] ?? null)->toBe('2026-12-01T12:20:00+00:00');
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data.cache_valid_until', '2026-12-01T12:20:00+00:00');
});

it('does not extend a cached delivery when the next forecast extends source expiry', function (): void {
    $this->weather->expiresAt = '2026-12-01T12:20:00Z';
    ($this->run)(($this->start)()->assertAccepted()->json('data.id'));
    $this->weather->expiresAt = '2026-12-01T12:40:00Z';
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data.cache_valid_until', '2026-12-01T12:20:00+00:00');
});

it('collects selected-point facts and isolates them from catalogue and other selected-point caches', function (): void {
    config(['ai.routes.DAILY_RECOMMENDATION' => recommendationPointPolicy()]);
    $this->scope['selected_point'] = ['latitude' => 60.1234, 'longitude' => 23.9876];
    $first = ($this->start)()->assertAccepted()->json('data.id');
    $input = json_decode(DailyRecommendationInput::query()->findOrFail($first)->input_json, true, flags: JSON_THROW_ON_ERROR);
    expect($input['facts']['location_role'])->toBe('selected_fishing_point')
        ->and($input['facts']['selected_point'])->toBe(['latitude' => 60.1234, 'longitude' => 23.9876])
        ->and($this->weather->locations[0]->latitude)->toBe(60.1234)
        ->and($this->weather->locations[0]->longitude)->toBe(23.9876)
        ->and(json_encode(Operation::query()->findOrFail($first)->payload))->not->toContain('60.12', '23.99', 'latitude', 'longitude');
    $disclosed = (new App\Modules\Ai\Application\Privacy\InputDisclosure())->prepare(json_decode(json_encode($input, JSON_THROW_ON_ERROR), flags: JSON_THROW_ON_ERROR))->json;
    expect($disclosed)->toContain('selected_fishing_point')->not->toContain('60.1234', '23.9876', 'latitude', 'longitude');
    expect(($this->run)($first)->status)->toBe(OperationStatus::Succeeded);
    $this->getJson('/api/v1/recommendations?' . http_build_query($this->scope), $this->headers)->assertOk()->assertJsonPath('data.cached', true);
    $samePoint = [...$this->scope, 'selected_point' => ['latitude' => 60.1234, 'longitude' => 23.9876]];
    $this->getJson('/api/v1/recommendations?' . http_build_query($samePoint), $this->headers)->assertOk()->assertJsonPath('data.cached', true);
    $other = [...$this->scope, 'selected_point' => ['latitude' => 60.12341, 'longitude' => 23.9876]];
    $this->getJson('/api/v1/recommendations?' . http_build_query($other), $this->headers)->assertOk()->assertJsonPath('data', null);
    $this->postJson('/api/v1/recommendations/generate', $other, $this->headers)->assertUnprocessable()->assertJsonPath('code', 'idempotency_key_reused');
    unset($this->scope['selected_point']);
    $this->getJson('/api/v1/recommendations?' . http_build_query($this->scope), $this->headers)->assertOk()->assertJsonPath('data', null);
});

it('rejects incomplete, out-of-range and unsupported selected-point values', function (array $point): void {
    $this->scope['selected_point'] = $point;
    ($this->start)()->assertUnprocessable();
    expect(Operation::query()->count())->toBe(0);
})->with([
    'latitude only' => [['latitude' => 60]],
    'longitude only' => [['longitude' => 24]],
    'outside latitude range' => [['latitude' => 91, 'longitude' => 24]],
    'outside longitude range' => [['latitude' => 60, 'longitude' => -181]],
    'unexpected field' => [['latitude' => 60, 'longitude' => 24, 'name' => 'untrusted']],
]);


it('rejects mixed catalogue and point generation plans before any model call', function (bool $pointPrimary): void {
    $policy = recommendationPointPolicy();
    $policy[$pointPrimary ? 'fallback_version' : 'primary_version'] = $pointPrimary ? 'fallback/v1' : 'primary/v1';
    config(['ai.routes.DAILY_RECOMMENDATION' => $policy]);
    $this->scope['selected_point'] = ['latitude' => 60.1234, 'longitude' => 23.9876];
    $this->getJson('/api/v1/recommendations?' . http_build_query($this->scope), $this->headers)->assertOk()->assertJsonPath('data', null);
    ($this->start)()->assertServiceUnavailable();
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([])->and(Operation::query()->count())->toBe(0);
})->with([true, false]);

it('never sends an old catalogue operation to a newly selected-point generation plan', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    config(['ai.routes.DAILY_RECOMMENDATION' => recommendationPointPolicy()]);
    expect(($this->run)($id)->status)->toBe(OperationStatus::Failed)
        ->and($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([])
        ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
});

it('generates a bounded personalized projection and rejects history changed during a call', function (bool $changeDuringCall): void {
    $manifest = GatewayFixture::manifest(AiTaskType::DailyRecommendation);
    foreach ($manifest['tasks'] as &$task) {
        $task['version'] .= '-history';
        $task['input_contract_version'] = App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION;
    }
    unset($task);
    GatewayFixture::register($manifest);
    config(['ai.routes.DAILY_RECOMMENDATION' => ['primary_version' => 'primary/v1-history', 'fallback_version' => 'fallback/v1-history', ...array_diff_key(GatewayFixture::policy(), ['primary_version' => true, 'fallback_version' => true])]]);
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $session = $wire['session'];
    $session['session']['owner_id'] = $this->owner->id;
    $session['session']['input']['waterbody_id'] = $this->scope['waterbody_id'];
    $session['session']['input']['timezone'] = 'Europe/Helsinki';
    $session['session']['started_at'] = '2026-11-30T10:00:00Z';
    $session['session']['initial_snapshot']['captured_at'] = '2026-11-30T10:00:00Z';
    $session['session']['ended_at'] = '2026-11-30T11:00:00Z';
    $history = app(App\Modules\FishingSessions\Application\FishingHistory::class);
    expect($history->apply($this->owner->id, 'fishing_session', $wire['session_id'], null, $session)->code)->toBeNull();
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $stored = json_decode(DailyRecommendationInput::query()->findOrFail($id)->input_json, true, flags: JSON_THROW_ON_ERROR);
    expect($stored['relevant_history'])->toHaveCount(1)
        ->and($stored['relevant_history'][0]['data']['negative_experience'])->toBeTrue();
    if ($changeDuringCall) {
        $reply = $this->reply;
        $this->reply = function (AiModelCall $call) use ($reply, $history, $session, $wire): AiModelReply {
            $session['deleted'] = true;
            $history->apply($this->owner->id, 'fishing_session', $wire['session_id'], 1, $session);
            return $reply($call);
        };
    }
    $finished = ($this->run)($id);
    if ($changeDuringCall) {
        expect($finished->status)->toBe(OperationStatus::Failed)
            ->and($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(0)
            ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
        return;
    }
    expect($finished->status)->toBe(OperationStatus::Succeeded)->and($this->primary->calls)->toHaveCount(1);
    $disclosed = $this->primary->calls[0]->inputJson;
    expect($disclosed)->not->toContain($wire['session_id'], $this->owner->id, 'Synthetic offline fishing place')
        ->and(json_decode($disclosed, true)['relevant_history'][0]['id'])->toBe('history_1');
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data.cached', true);
    $session['deleted'] = true;
    expect($history->apply($this->owner->id, 'fishing_session', $wire['session_id'], 1, $session)->code)->toBeNull();
    $this->getJson($this->url, $this->headers)->assertOk()->assertJsonPath('data', null);
    expect($this->primary->calls)->toHaveCount(1);
})->with([false, true]);
