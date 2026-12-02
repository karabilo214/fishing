<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Modules\Recommendation\Application\Ranking\WaterbodyRankingHandler;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Modules\Weather\Application\Facts\WeatherRecommendationFacts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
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

final class RankingWeatherFixture implements DailyFactSource
{
    public float $wind = 1.0;
    public ?string $expiresAt = '2026-12-01T13:00:00Z';
    public function collect(DailyFactsRequest $request, GeoPoint $location): array
    {
        return ['weather' => FactSection::known(
            ['hours' => [['time' => '2026-12-01T12:00:00+00:00', 'kind' => 'forecast', 'air_temperature_k' => 275.15,
                'sea_level_pressure_pa' => 100000.0, 'wind_speed_m_s' => $this->wind, 'wind_gust_m_s' => null, 'wind_direction_deg' => 90.0,
                'relative_humidity' => 0.7, 'cloud_cover' => 0.2, 'precipitation_next_hour_m' => 0.0, 'thunder_probability' => null,
                'symbol' => 'cloudy', 'sources' => ['fixture-weather'], 'spread' => []]], 'pressure_change_pa' => null,
                'pressure_change_at' => null, 'location_precision_deg' => 0.01],
            [['id' => 'fixture-weather', 'expires_at' => $this->expiresAt]],
            $this->expiresAt === null ? null : new DateTimeImmutable($this->expiresAt),
        ),
            'weather_alerts' => FactSection::missing('fixture_unavailable'), 'astronomy' => FactSection::missing('fixture_unavailable')];
    }
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    Queue::fake();
    DB::table('data_providers')->where('id', 'gbif-occurrences')->update(['enabled' => false]);
    $manifest = GatewayFixture::manifest(AiTaskType::WaterbodyAnalysis);
    foreach ($manifest['tasks'] as &$task) {
        $task['input_contract_version'] = 'ai-ranking-input/v1';
        $task['output_contract_version'] = 'ai-ranking-output/v1';
    }
    unset($task);
    GatewayFixture::register($manifest);
    config(['ai.routes.WATERBODY_ANALYSIS' => GatewayFixture::policy(), 'recommendation.ranking_enabled' => true]);
    $this->owner = User::factory()->create();
    $this->headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $this->owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $this->headers['Idempotency-Key'] = (string) Str::uuid();
    $this->weather = new RankingWeatherFixture();
    app()->instance(WeatherRecommendationFacts::class, $this->weather);
    $ids = [];
    foreach (['ranking-a', 'ranking-b'] as $sourceId) {
        app(WaterbodyImporter::class)->import([json_encode(['type' => 'Feature',
            'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
            'properties' => ['source' => 'hydrolakes-v10', 'source_id' => $sourceId, 'name' => 'PRIVATE_NAME_CANARY', 'kind' => 'lake', 'country_code' => 'FI', 'area_m2' => 150000]], JSON_THROW_ON_ERROR)]);
        $ids[] = WaterbodyId::for('hydrolakes-v10', $sourceId);
    }
    sort($ids);
    $this->scope = ['waterbody_ids' => $ids, 'date' => '2026-12-01', 'timezone' => 'UTC', 'language' => 'ru'];
    $this->mode = 'valid';
    $this->reply = function (AiModelCall $call): AiModelReply {
        $input = json_decode($call->inputJson, true, flags: JSON_THROW_ON_ERROR);
        $base = Fixture::output(AiTaskType::WaterbodyAnalysis)['recommendations'][0];
        $base['fact_claim_ids'] = [];
        $recommendations = [];
        foreach (array_reverse($input['candidates']) as $candidate) {
            $recommendations[] = [...$base, 'id' => $candidate['id'], 'reason' => 'Conditional interpretation; no catch guarantee.'];
        }
        $excluded = [];
        $claims = [];
        if ($this->mode === 'foreign') {
            $recommendations[0]['id'] = 'candidate_999';
        }
        if ($this->mode === 'duplicate') {
            $recommendations[1]['id'] = $recommendations[0]['id'];
        }
        if ($this->mode === 'omitted') {
            array_pop($recommendations);
        }
        if ($this->mode === 'excluded') {
            $item = array_pop($recommendations);
            $excluded[] = ['id' => $item['id'], 'reason' => 'Interpretation is insufficient for this option.'];
        }
        if (in_array($this->mode, ['fact', 'wrong_fact', 'cross_fact', 'hidden_fact'], true)) {
            $key = $this->mode === 'cross_fact' ? 'candidate_1' : $recommendations[0]['id'];
            $section = $key . '_weather';
            $source = $input['facts']['sections'][$section]['sources'][0]['id'];
            $value = $input['facts']['sections'][$section]['data']['hours'][0]['wind_speed_m_s'];
            $claims[] = ['id' => 'wind', 'section' => $section, 'path' => '/hours/0/wind_speed_m_s', 'value' => $this->mode === 'wrong_fact' ? 999 : $value, 'source_ids' => [$source]];
            if ($this->mode === 'hidden_fact') {
                $claims[0]['section'] = $key . '_waterbody';
                $claims[0]['path'] = '/name';
                $claims[0]['value'] = 'PRIVATE_NAME_CANARY';
            }
            $recommendations[0]['fact_claim_ids'] = ['wind'];
            $recommendations[0]['source_ids'] = [$source];
        }
        if (in_array($this->mode, ['all_excluded', 'all_excluded_bad_status'], true)) {
            foreach ($recommendations as $item) {
                $excluded[] = ['id' => $item['id'], 'reason' => 'Insufficient basis for a useful comparison.'];
            }
            $recommendations = [];
        }
        return new AiModelReply(Fixture::json(['schema_version' => 'ai-ranking-output/v1', 'task_type' => 'WATERBODY_ANALYSIS', 'status' => $this->mode === 'all_excluded' ? 'unavailable' : 'partial',
            'data_quality' => 'partial', 'recommendations' => $recommendations, 'excluded' => $excluded, 'fact_claims' => $claims,
            'missing_data' => $input['facts']['gaps'], 'valid_until' => '2026-12-01T12:30:00Z']));
    };
    $this->primary = new AiGatewayAdapter('fixture-primary', $this->reply);
    $this->fallback = new AiGatewayAdapter('fixture-fallback', $this->reply);
    app()->instance(ModelAdapters::class, new ModelAdapters([$this->primary, $this->fallback]));
    $this->quotas = app(QuotaService::class);
    $this->balance = $this->quotas->allocate(
        (string) Str::uuid(),
        $this->owner->id,
        WaterbodyRankingHandler::TYPE,
        5,
        new DateTimeImmutable('2026-12-01Z'),
        new DateTimeImmutable('2026-12-02Z'),
    );
    $this->start = fn(array $headers = []) => $this->postJson('/api/v1/recommendations/ranking/generate', $this->scope, [...$this->headers, ...$headers]);
    $this->read = fn() => $this->getJson('/api/v1/recommendations/ranking?' . http_build_query($this->scope), $this->headers);
    $this->run = function (string $id): Operation {
        (new RunOperation($id))->handle(app(OperationService::class));
        return Operation::query()->findOrFail($id);
    };
});

afterEach(function (): void {
    Operation::flushEventListeners();
    CarbonImmutable::setTestNow();
});

it('preserves model order, explains each selected waterbody and provides a free private cache', function (): void {
    ($this->read)()->assertOk()->assertJsonPath('data', null);
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Succeeded)->and(array_column($finished->result['ranking'], 'waterbody_id'))->toBe(array_reverse($this->scope['waterbody_ids']))
        ->and($finished->result['ranking'][0]['regulations'])->toBe('unknown')->and($finished->result['quota_units'])->toBe(1)
        ->and($this->primary->calls)->toHaveCount(1);
    $disclosed = $this->primary->calls[0]->inputJson;
    foreach ([$this->owner->id, 'PRIVATE_NAME_CANARY', ...$this->scope['waterbody_ids']] as $private) {
        expect($disclosed)->not->toContain($private);
    }
    $this->quotas->setLimit($this->owner->id, $this->balance->id, 1, (string) Str::uuid());
    ($this->read)()->assertOk()->assertJsonPath('data.cached', true);
    ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertOk()->assertJsonPath('data.quota_units', 0);
    expect(Operation::query()->count())->toBe(1);
    Http::assertNothingSent();
});

it('rejects invented membership, duplicate/omitted candidates and false or cross-candidate facts', function (string $mode): void {
    $this->mode = $mode;
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Failed)->and($finished->result)->toBeNull()
        ->and($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
    ($this->read)()->assertOk()->assertJsonPath('data', null);
})->with(['foreign', 'duplicate', 'omitted', 'wrong_fact', 'cross_fact', 'hidden_fact', 'all_excluded_bad_status']);

it('accepts grounded claims and explicit exclusion while accounting for every candidate', function (string $mode): void {
    $this->mode = $mode;
    $finished = ($this->run)(($this->start)()->assertAccepted()->json('data.id'));
    expect($finished->status)->toBe(OperationStatus::Succeeded)
        ->and(count($finished->result['ranking']) + count($finished->result['excluded']))->toBe(2);
    if ($mode === 'fact') {
        expect($finished->result['sources'][0]['origin_id'])->toBe('fixture-weather');
    }
})->with(['fact', 'excluded', 'all_excluded']);

it('uses permanent idempotency and an immutable encrypted snapshot after cache loss', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $raw = DB::table('waterbody_ranking_inputs')->where('operation_id', $id)->value('input_json');
    expect($raw)->not->toContain('PRIVATE_NAME_CANARY', 'candidate_1', $this->owner->id);
    ($this->run)($id);
    Cache::flush();
    $this->weather->wind = 9;
    ($this->start)()->assertAccepted()->assertJsonPath('data.id', $id);
    expect($this->primary->calls)->toHaveCount(1);
    Cache::flush();
    $this->scope['language'] = 'uk';
    ($this->start)()->assertUnprocessable()->assertJsonPath('code', 'idempotency_key_reused');
});

it('releases a queued cache hit and keeps one charge on a generating-operation retry', function (): void {
    $first = ($this->start)()->assertAccepted()->json('data.id');
    $second = ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertAccepted()->json('data.id');
    $failOnce = true;
    Operation::saving(function (Operation $row) use ($first, &$failOnce): void {
        if ($row->id === $first && $row->status === OperationStatus::Succeeded && $failOnce) {
            $failOnce = false;
            throw new RuntimeException('Fixture storage failure.');
        }
    });
    expect(fn() => ($this->run)($first))->toThrow(RuntimeException::class);
    expect(($this->run)($first)->result['quota_units'])->toBe(1)->and(($this->run)($second)->result['quota_units'])->toBe(0)
        ->and($this->primary->calls)->toHaveCount(1)->and($this->quotas->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(1);
});

it('does not call AI on weather changes during reads and honours the monetary stop', function (): void {
    ($this->run)(($this->start)()->assertAccepted()->json('data.id'));
    $this->weather->wind += 0.000001;
    ($this->read)()->assertOk()->assertJsonPath('data', null);
    config(['ai.budget.daily' => '0']);
    $id = ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe(OperationStatus::Failed)->and($finished->error['code'])->toBe('ai_budget_unavailable')->and($this->primary->calls)->toHaveCount(1);
});

it('requires authentication, strict server scope and explicit activation', function (): void {
    $this->getJson('/api/v1/recommendations/ranking?' . http_build_query($this->scope))->assertUnauthorized();
    $this->scope['facts'] = ['invented' => true];
    ($this->start)()->assertUnprocessable();
    unset($this->scope['facts']);
    config(['recommendation.ranking_enabled' => false]);
    ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertServiceUnavailable();
    expect(Operation::query()->count())->toBe(0);
});

it('checks prohibitions independently and delivers the server decision for each candidate', function (string $mode, bool $accepted): void {
    $this->mode = $mode;
    app()->instance(AiRegulationVerifier::class, new class ($this->scope['waterbody_ids'][0]) implements AiRegulationVerifier {
        public function __construct(private readonly string $blocked) {}
        public function decision(OperationContext $context, string $inputJson, DateTimeImmutable $at): AiRegulationDecision
        {
            $input = json_decode($inputJson, true, flags: JSON_THROW_ON_ERROR);
            return $input['facts']['waterbody_id'] === $this->blocked ? AiRegulationDecision::Prohibited : AiRegulationDecision::Unknown;
        }
    });
    $id = ($this->start)()->assertAccepted()->json('data.id');
    $finished = ($this->run)($id);
    expect($finished->status)->toBe($accepted ? OperationStatus::Succeeded : OperationStatus::Failed);
    if ($accepted) {
        expect($finished->result['excluded'][0]['regulations'])->toBe('prohibited')
            ->and($finished->result['excluded'][0]['waterbody_id'])->toBe($this->scope['waterbody_ids'][0]);
    } else {
        expect($this->quotas->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
    }
})->with([['valid', false], ['excluded', true]]);

it('does not share ranking results with another owner', function (): void {
    $id = ($this->start)()->assertAccepted()->json('data.id');
    ($this->run)($id);
    $other = User::factory()->create();
    $headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device('Other')])->json('data.access_token'));
    $this->getJson('/api/v1/recommendations/ranking?' . http_build_query($this->scope), $headers)->assertOk()->assertJsonPath('data', null);
    $this->getJson('/api/v1/operations/' . $id, $headers)->assertNotFound();
    expect($this->primary->calls)->toHaveCount(1);
});

it('rejects duplicated candidate UUIDs and does not silently truncate the technical request bound', function (): void {
    $this->scope['waterbody_ids'][1] = strtoupper($this->scope['waterbody_ids'][0]);
    ($this->start)()->assertUnprocessable();
    $this->scope['waterbody_ids'] = array_map(static fn(): string => (string) Str::uuid(), range(1, 65));
    ($this->start)(['Idempotency-Key' => (string) Str::uuid()])->assertUnprocessable();
    expect(Operation::query()->count())->toBe(0);
});


it('does not keep a longer model validity when weather validity shortens', function (): void {
    ($this->run)(($this->start)()->assertAccepted()->json('data.id'));
    $this->weather->expiresAt = '2026-12-01T12:20:00Z';
    ($this->read)()->assertOk()->assertJsonPath('data', null);
});
