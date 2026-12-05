<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Modules\PhotoAnalysis\Application\PhotoAnalysisHandler;
use App\Modules\Quota\Application\QuotaService;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Recommendation\RecommendationWaterbody;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Tests\Support\AiGatewayFixture;

/** @param list<string> $missing */
function placePhotoAnswer(array $missing = ['waterbody', 'depths']): array
{
    return [
        'schema_version' => PhotoAnalysisHandler::OUTPUT_CONTRACT,
        'task_type' => 'PHOTO_ANALYSIS',
        'status' => 'partial',
        'data_quality' => 'partial',
        'recommendations' => [],
        'missing_data' => $missing,
        'valid_until' => null,
        'fact_claims' => [],
        'findings' => [
            ['kind' => 'observation', 'cells' => ['A1', 'B1'], 'text' => 'PRIVATE_PLACE_CANARY: visible reeds.', 'confidence' => 0.7],
            ['kind' => 'assumption', 'cells' => ['C3'], 'text' => 'Surface glare may obscure this part of the photo.', 'confidence' => null],
        ],
    ];
}

/** @param array<string, mixed> $answer */
function placePhotoOpenAi(array $answer): array
{
    return ['object' => 'response', 'status' => 'completed', 'output' => [
        ['type' => 'message', 'role' => 'assistant', 'content' => [
            ['type' => 'output_text', 'text' => json_encode($answer, JSON_THROW_ON_ERROR)],
        ]],
    ]];
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-03T12:00:00Z');
    Http::preventStrayRequests();
    Queue::fake();
    Storage::fake('media-private');
    $manifest = AiGatewayFixture::manifest(AiTaskType::PhotoAnalysis);
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    foreach ($manifest['tasks'] as &$task) {
        $task['input_contract_version'] = PhotoAnalysisHandler::INPUT_CONTRACT;
        $task['output_contract_version'] = PhotoAnalysisHandler::OUTPUT_CONTRACT;
    }
    unset($task);
    $manifest['instructions'][0]['body'] = file_get_contents(base_path('app/Modules/Ai/Resources/instructions/v2/place_photo_analysis.txt'));
    AiGatewayFixture::register($manifest);
    config([
        'photo_analysis.enabled' => true,
        'ai.routes.PHOTO_ANALYSIS' => [...AiGatewayFixture::policy(), 'fallback_version' => null],
        'ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_PLACE_KEY'],
        'ai.providers.anthropic' => ['enabled' => true, 'api_key' => 'SYNTHETIC_PLACE_FALLBACK'],
    ]);
    $this->owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', [
        'email' => $this->owner->email, 'password' => 'password', 'device' => device(),
    ])->json('data.access_token')));
    $this->photo = (string) Str::uuid();
    $image = imagecreatetruecolor(2048, 512);
    ob_start();
    imagejpeg($image, null, 100);
    $bytes = (string) ob_get_clean();
    unset($image);
    $clean = new CleanPhoto($bytes, 'image/jpeg', 2048, 512);
    app(MediaStore::class)->upload($this->owner->id, $this->photo, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $this->sourceSha = hash('sha256', $bytes);
    app(QuotaService::class)->allocate(
        (string) Str::uuid(),
        $this->owner->id,
        PhotoAnalysisHandler::TYPE,
        2,
        new DateTimeImmutable('2026-12-03T00:00:00Z'),
        new DateTimeImmutable('2026-12-04T00:00:00Z'),
    );
    $this->withHeader('Idempotency-Key', 'place-analysis-fixture-0001');
});

it('analyzes one bounded private image once and reads the encrypted owner result without a second charge', function (): void {
    $captured = null;
    Http::fake(['api.openai.com/*' => function ($request) use (&$captured) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        $captured = $request->data();

        return Http::response(placePhotoOpenAi(placePhotoAnswer()), 200);
    }]);
    $request = ['media_id' => $this->photo, 'language' => 'en'];
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    expect(Operation::findOrFail($id)->type)->toBe(PhotoAnalysisHandler::TYPE);
    expect(DB::table('photo_analysis_inputs')->where('operation_id', $id)->value('input_ciphertext'))->not->toContain($this->photo);
    (new RunOperation($id))->handle(app(OperationService::class));
    $operation = Operation::findOrFail($id);
    expect($operation->status)->toBe(OperationStatus::Succeeded, json_encode($operation->error));
    expect(json_encode($operation->result))->not->toContain('PRIVATE_PLACE_CANARY');
    $this->getJson('/api/v1/operations/' . $id)->assertOk()->assertHeader('Cache-Control', 'no-store, private')
        ->assertJsonPath('data.result.grid', PhotoAnalysisHandler::GRID)
        ->assertJsonPath('data.result.source_sha256', $this->sourceSha)
        ->assertJsonPath('data.result.analysis.findings.0.kind', 'observation')
        ->assertJsonPath('data.result.analysis.findings.1.kind', 'assumption')
        ->assertJsonPath('data.result.quota_units', 1);
    $this->postJson('/api/v1/photo-analysis', [...$request, 'waterbody_id' => null])->assertAccepted()->assertJsonPath('data.id', $id);
    $this->getJson('/api/v1/operations/' . $id)->assertOk();
    Http::assertSentCount(1);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(1);
    $parts = $captured['input'][1]['content'];
    expect($parts[0]['text'])->not->toContain($this->owner->id, $this->photo, $this->sourceSha);
    expect($parts[1]['type'])->toBe('input_image');
    expect($parts[1]['image_url'])->toStartWith('data:image/jpeg;base64,');
    $info = getimagesizefromstring(base64_decode(explode(',', $parts[1]['image_url'], 2)[1], true));
    expect([$info[0], $info[1]])->toBe([1024, 256]);
    expect(DB::table('user_tackle')->count())->toBe(0);
});

it('keeps the first sourced snapshot private and does not turn a catalogue centroid into angler position', function (): void {
    app(WaterbodyImporter::class)->import([json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[26, 58], [26.01, 58], [26.01, 58.01], [26, 58.01], [26, 58]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'photo-fixture', 'kind' => 'lake', 'name' => 'Synthetic waterbody', 'country_code' => 'EE', 'area_m2' => 650000],
    ], JSON_THROW_ON_ERROR)]);
    $lake = WaterbodyId::for('hydrolakes-v10', 'photo-fixture');
    $facts = new class implements RecommendationWaterbodies {
        public float $depth = 2.0;
        public function find(string $id): ?RecommendationWaterbody
        {
            return new RecommendationWaterbody(new GeoPoint(58.005, 26.005), [
                'waterbody' => FactSection::known(['name' => 'PRIVATE_PLACE_CONTEXT', 'kind' => 'lake', 'area_m2' => 650000], [['id' => 'synthetic-waterbody-source']], new DateTimeImmutable('2026-12-03T12:01:00Z')),
                'depths' => FactSection::known(['mean_depth_m' => $this->depth], [['id' => 'synthetic-depth-source']], new DateTimeImmutable('2026-12-03T12:01:00Z')),
                'species' => FactSection::known(['invented_extra_context' => true], [['id' => 'not-selected']]),
            ]);
        }
    };
    app()->instance(RecommendationWaterbodies::class, $facts);
    $request = ['media_id' => strtoupper($this->photo), 'language' => 'en', 'waterbody_id' => strtoupper($lake)];
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    $ciphertext = DB::table('photo_analysis_inputs')->where('operation_id', $id)->value('input_ciphertext');
    expect($ciphertext)->not->toContain('PRIVATE_PLACE_CONTEXT');
    expect(json_encode(Operation::findOrFail($id)->payload))->not->toContain('PRIVATE_PLACE_CONTEXT');
    $facts->depth = 999.0;
    $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en', 'waterbody_id' => $lake])
        ->assertAccepted()->assertJsonPath('data.id', $id);
    expect(DB::table('photo_analysis_inputs')->where('operation_id', $id)->value('input_ciphertext'))->toBe($ciphertext);
    $captured = null;
    Http::fake(['api.openai.com/*' => function ($request) use (&$captured) {
        $captured = $request->data();

        return Http::response(placePhotoOpenAi(placePhotoAnswer([])), 200);
    }]);
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Succeeded);
    $wire = $captured['input'][1]['content'][0]['text'];
    expect($wire)->not->toContain($lake, $this->owner->id, $this->photo, '58.005', '26.005', 'invented_extra_context', '999');
    $input = json_decode(app(Illuminate\Contracts\Encryption\Encrypter::class)->decrypt($ciphertext, false), true, flags: JSON_THROW_ON_ERROR);
    expect($input['facts']['sections']['depths']['data']['mean_depth_m'])->toBe(2);
    expect(array_keys($input['facts']['sections']))->toBe(['waterbody', 'depths']);
    expect($input['facts'])->not->toHaveKeys(['latitude', 'longitude', 'location']);
    $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])
        ->assertUnprocessable()->assertJsonPath('code', 'idempotency_key_reused');
    CarbonImmutable::setTestNow('2026-12-03T12:02:00Z');
    $this->getJson('/api/v1/operations/' . $id)->assertStatus(502)->assertJsonPath('code', 'ai_response_invalid');
    Http::assertSentCount(1);
});

it('chooses only an admitted casting alias in the photo operation and charges once', function (bool $invented, bool $partial): void {
    app(WaterbodyImporter::class)->import([json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[26, 58], [26.01, 58], [26.01, 58.01], [26, 58.01], [26, 58]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'casting-photo', 'kind' => 'lake', 'name' => 'Synthetic waterbody', 'area_m2' => 650000],
    ], JSON_THROW_ON_ERROR)]);
    $lake = WaterbodyId::for('hydrolakes-v10', 'casting-photo');
    app()->instance(RecommendationWaterbodies::class, new class implements RecommendationWaterbodies {
        public function find(string $id): ?RecommendationWaterbody
        {
            return new RecommendationWaterbody(new GeoPoint(58.005, 26.005), [
                'waterbody' => FactSection::known(['kind' => 'lake', 'area_m2' => 650000], [['id' => 'casting-waterbody-source']]),
                'depths' => FactSection::known(['mean_depth_m' => 2.0], [['id' => 'casting-depth-source']]),
            ]);
        }
    });
    $manifest = AiGatewayFixture::manifest(AiTaskType::PhotoAnalysis);
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    $manifest['instructions'][0]['version'] = 'casting-fixture/v2';
    foreach ($manifest['tasks'] as &$task) {
        $task['version'] = str_replace('/v1', '/v2', $task['version']);
        $task['instruction_version'] = 'casting-fixture/v2';
        $task['input_contract_version'] = $partial
            ? PhotoAnalysisHandler::COVERAGE_INPUT_CONTRACT
            : PhotoAnalysisHandler::CASTING_INPUT_CONTRACT;
        $task['output_contract_version'] = PhotoAnalysisHandler::CASTING_OUTPUT_CONTRACT;
    }
    unset($task);
    AiGatewayFixture::register($manifest);
    config(['ai.routes.PHOTO_ANALYSIS.primary_version' => 'primary/v2']);

    $answer = placePhotoAnswer([]);
    $answer['schema_version'] = PhotoAnalysisHandler::CASTING_OUTPUT_CONTRACT;
    $answer['selected_casting_candidate'] = $invented ? 'zone_2' : 'zone_1';
    $wire = '';
    Http::fake(['api.openai.com/*' => function ($request) use (&$wire, &$answer) {
        $wire = $request->data()['input'][1]['content'][0]['text'];
        return Http::response(placePhotoOpenAi($answer));
    }]);
    $request = [
        'media_id' => $this->photo, 'language' => 'en', 'waterbody_id' => $lake,
        'casting' => ['method' => 'spinning', 'target_species' => 'Esox lucius', 'candidates' => [[
            'distance_min_m' => 10, 'distance_max_m' => 20, 'depth_min_m' => 1.5,
            'depth_max_m' => 2.5, 'quality' => 50,
            ...($partial ? ['partial_depth_coverage' => true] : []),
            'polygon' => [[0.2, 0.4], [0.3, 0.4], [0.3, 0.6], [0.2, 0.6]],
        ]]],
    ];
    $forged = $request;
    $forged['casting']['candidates'][0]['latitude'] = 58.005;
    $this->postJson('/api/v1/photo-analysis', $forged)->assertUnprocessable();
    $invalidCoverage = $request;
    $invalidCoverage['casting']['candidates'][0]['partial_depth_coverage'] = 1;
    $this->postJson('/api/v1/photo-analysis', $invalidCoverage)->assertUnprocessable();
    if (! $partial) {
        $unsupportedCoverage = $request;
        $unsupportedCoverage['casting']['candidates'][0]['partial_depth_coverage'] = true;
        $this->postJson('/api/v1/photo-analysis', $unsupportedCoverage)->assertServiceUnavailable();
    }
    $this->postJson('/api/v1/photo-analysis', [...$request, 'casting' => []])->assertUnprocessable();
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->assertJsonPath('data.id', $id);
    $changed = $request;
    $changed['casting']['candidates'][0]['depth_min_m'] = 1.6;
    $this->postJson('/api/v1/photo-analysis', $changed)->assertUnprocessable()->assertJsonPath('code', 'idempotency_key_reused');

    if ($invented) {
        expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    } else {
        expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Succeeded);
        $this->getJson('/api/v1/operations/' . $id)->assertOk()
            ->assertJsonPath('data.result.analysis.selected_casting_candidate', 'zone_1')
            ->assertJsonPath('data.result.quota_units', 1);
    }
    $projected = json_decode($wire, true, flags: JSON_THROW_ON_ERROR);
    expect($projected['casting_candidates'][0]['id'])->toBe('zone_1');
    if ($partial) {
        expect($projected['casting_candidates'][0]['partial_depth_coverage'])->toBeTrue();
    } else {
        expect($projected['casting_candidates'][0])->not->toHaveKey('partial_depth_coverage');
    }
    expect($wire)->not->toContain($lake, $this->photo, 'latitude', 'longitude');
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe($invented ? 0 : 1);
    Http::assertSentCount(1);
    if (! $invented) {
        $answer['selected_casting_candidate'] = null;
        unset($request['casting']);
        $this->withHeader('Idempotency-Key', 'legacy-photo-with-v2-config');
        $legacy = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
        (new RunOperation($legacy))->handle(app(OperationService::class));
        $this->getJson('/api/v1/operations/' . $legacy)->assertOk()
            ->assertJsonPath('data.result.analysis.schema_version', PhotoAnalysisHandler::OUTPUT_CONTRACT)
            ->assertJsonMissingPath('data.result.analysis.selected_casting_candidate');
        Http::assertSentCount(2);
    }
})->with([
    'full coverage' => [false, false],
    'partial coverage' => [false, true],
    'invented alias with partial coverage' => [true, true],
]);

it('sends sourced catalogue and habitat context with validated casting priorities and no private position', function (string $mode): void {
    app(WaterbodyImporter::class)->import([json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[26, 58], [26.01, 58], [26.01, 58.01], [26, 58.01], [26, 58]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'context-photo', 'kind' => 'lake', 'name' => 'Fixture Lake', 'area_m2' => 650000],
    ], JSON_THROW_ON_ERROR)]);
    $lake = WaterbodyId::for('hydrolakes-v10', 'context-photo');
    app()->instance(RecommendationWaterbodies::class, new class implements RecommendationWaterbodies {
        public function find(string $id): ?RecommendationWaterbody
        {
            return new RecommendationWaterbody(new GeoPoint(58.012345, 26.047891), [
                'waterbody' => FactSection::known(['name' => 'Fixture Lake', 'kind' => 'lake', 'country_code' => 'EE',
                    'position' => 'PRIVATE_FISHING_POSITION'], [['id' => 'fixture-waterbody']]),
                'depths' => FactSection::missing('depth_data_missing'),
            ], FactSection::known([
                'status' => 'unknown', 'checked_at' => '2026-12-03T11:00:00Z', 'truncated' => false,
                'species' => [],
                'basin_species' => [['scientific_name' => 'Esox lucius', 'presence_scope' => 'basin_context',
                    'habitat' => ['freshwater' => true, 'lakes' => true, 'streams' => true, 'coordinates' => 'PRIVATE_HABITAT_POSITION']]],
            ], [['id' => 'fixture-species'], ['id' => 'fishbase-habitat-profiles']], partialReason: 'presence_incomplete'));
        }
    });
    $manifest = AiGatewayFixture::manifest(AiTaskType::PhotoAnalysis);
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    $manifest['instructions'][0]['version'] = 'context-fixture/v1';
    $withTactics = in_array($mode, ['casting tactics', 'frame tactics', 'anchored point', 'mixed points', 'off-water point', 'no verified water', 'wrong point cell', 'unknown depth band', 'reason client'], true);
    $withReasons = $withTactics || in_array($mode, ['casting reason', 'frame reason', 'missing reason', 'older client'], true);
    $output = $withTactics ? PhotoAnalysisHandler::POINT_TACTICS_OUTPUT_CONTRACT
        : ($withReasons ? PhotoAnalysisHandler::POINT_REASONS_OUTPUT_CONTRACT : PhotoAnalysisHandler::CONTEXT_OUTPUT_CONTRACT);
    $manifest['tasks'] = [[
        ...$manifest['tasks'][0],
        'version' => 'context/v1',
        'instruction_version' => 'context-fixture/v1',
        'input_contract_version' => PhotoAnalysisHandler::CONTEXT_INPUT_CONTRACT,
        'output_contract_version' => $output,
    ]];
    AiGatewayFixture::register($manifest);
    config(['ai.routes.PHOTO_ANALYSIS.primary_version' => 'context/v1']);
    $answer = placePhotoAnswer(['depths', 'species']);
    $answer['schema_version'] = $output;
    $frameOnly = in_array($mode, ['without projection', 'unobserved frame cell', 'legacy result', 'frame reason', 'older client', 'frame tactics', 'anchored point', 'mixed points', 'off-water point', 'no verified water', 'wrong point cell', 'unknown depth band', 'reason client'], true);
    $answer['selected_casting_candidate'] = $frameOnly ? null : 'zone_1';
    $answer['casting_priorities'] = match ($mode) {
        'unknown' => [['id' => 'zone_2', 'priority' => 'high']],
        'duplicate' => [['id' => 'zone_1', 'priority' => 'high'], ['id' => 'zone_1', 'priority' => 'low']],
        'wrong selected priority' => [['id' => 'zone_1', 'priority' => 'medium']],
        'without projection', 'unobserved frame cell', 'legacy result', 'frame reason', 'older client', 'frame tactics', 'anchored point', 'mixed points', 'off-water point', 'no verified water', 'wrong point cell', 'unknown depth band', 'reason client' => [],
        default => [['id' => 'zone_1', 'priority' => 'high']],
    };
    $answer['recommendations'] = [[
        'id' => 'fixture-check-edge',
        'title' => 'Check the vegetation edge',
        'reason' => 'A visible edge provides a starting point for checking the depth.',
        'confidence' => null, 'source_ids' => [], 'tackle_ids' => [],
        'zone_ids' => [], 'warnings' => [], 'fact_claim_ids' => [],
    ]];
    $answer['frame_priorities'] = match ($mode) {
        'without projection', 'legacy result', 'frame reason', 'older client', 'frame tactics', 'anchored point', 'mixed points', 'off-water point', 'no verified water', 'wrong point cell', 'unknown depth band', 'reason client' => [['cell' => 'A1', 'priority' => 'medium']],
        'unobserved frame cell' => [['cell' => 'C3', 'priority' => 'high']],
        default => [],
    };
    if ($mode === 'without advice') {
        $answer['recommendations'] = [];
    }
    if ($withReasons && $mode !== 'missing reason') {
        $key = $frameOnly ? 'frame_priorities' : 'casting_priorities';
        $answer[$key][0]['reason'] = $frameOnly
            ? 'Visible cover borders this patch of water.'
            : 'The supplied depth range supports this retrieve.';
    }
    if ($withTactics) {
        $key = $frameOnly ? 'frame_priorities' : 'casting_priorities';
        $answer[$key][0]['tactics'] = [
            'tackle' => ['title' => 'Shallow crankbait', 'detail' => 'It passes over the vegetation.'],
            'retrieve' => ['title' => 'Retrieve with pauses', 'detail' => 'Pause beside the cover.'],
            'depths' => ['title' => 'Check the shallows', 'detail' => 'Work the edge before going deeper.', 'band_from_m' => $mode === 'unknown depth band' ? 20 : null],
        ];
        if ($frameOnly) {
            $answer[$key][0]['point'] = ['x' => $mode === 'wrong point cell' ? 0.5 : 0.2, 'y' => 0.2];
        }
        if ($mode === 'mixed points') {
            $answer['frame_priorities'][] = [
                ...$answer['frame_priorities'][0],
                'cell' => 'C3',
                'point' => ['x' => 0.87, 'y' => 0.82],
            ];
        }
        if ($mode === 'frame tactics') {
            $answer['recommendations'] = [];
            $answer['findings'] = [['text' => 'Incomplete technical finding.']];
        }
    }
    $projected = null;
    Http::fake(['api.openai.com/*' => function ($request) use (&$projected, $answer) {
        $wire = $request->data()['input'][1]['content'][0]['text'];
        expect($wire)->not->toContain('58.012345', '26.047891', 'PRIVATE_FISHING_POSITION', 'PRIVATE_HABITAT_POSITION');
        $projected = json_decode($wire, true, flags: JSON_THROW_ON_ERROR);

        return Http::response(placePhotoOpenAi($answer));
    }]);
    $request = ['media_id' => $this->photo, 'language' => 'ru', 'waterbody_id' => $lake];
    $request['activity'] = [['species' => 'Esox lucius', 'index' => 64.5, 'regional' => true]];
    if ($mode !== 'legacy result') {
        $request['include_priorities'] = true;
    }
    if (! $frameOnly) {
        $request['casting'] = ['method' => 'spinning', 'candidates' => [[
            'distance_min_m' => 10, 'distance_max_m' => 20, 'depth_min_m' => 1.5, 'depth_max_m' => 2.5, 'quality' => 50,
            'polygon' => [[0.2, 0.4], [0.3, 0.4], [0.3, 0.6], [0.2, 0.6]],
        ]]];
    }
    if ($withReasons && $mode !== 'older client') {
        $this->withHeader('X-Casting-Point-Reasons', $withTactics && $mode !== 'reason client' ? '2' : '1');
    }
    if (in_array($mode, ['anchored point', 'mixed points', 'off-water point', 'no verified water'], true)) {
        $request['frame_water_points'] = match ($mode) {
            'no verified water' => [],
            'off-water point' => [[0.25, 0.2]],
            default => [[0.2, 0.2]],
        };
    }
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));

    expect($projected['activity'])->toBe($request['activity']);
    expect($projected['frame_water_points'] ?? null)->toBe($request['frame_water_points'] ?? null);
    expect($projected['facts']['sections']['waterbody']['data'])->toMatchArray([
        'name' => 'Fixture Lake', 'catalogue_latitude' => 58, 'catalogue_longitude' => 26,
    ]);
    expect($projected['facts']['sections']['species']['data']['basin_species'][0])->toBe([
        'scientific_name' => 'Esox lucius', 'presence_scope' => 'basin_context',
        'habitat' => ['freshwater' => true, 'lakes' => true, 'streams' => true],
    ]);
    $valid = in_array($mode, ['supported', 'without projection', 'legacy result', 'frame reason', 'casting reason', 'older client', 'frame tactics', 'anchored point', 'mixed points', 'off-water point', 'no verified water', 'casting tactics', 'reason client'], true);
    expect(Operation::findOrFail($id)->status)->toBe($valid ? OperationStatus::Succeeded : OperationStatus::Failed);
    if ($mode === 'legacy result') {
        $this->getJson('/api/v1/operations/' . $id)->assertOk()
            ->assertJsonPath('data.result.analysis.schema_version', PhotoAnalysisHandler::OUTPUT_CONTRACT)
            ->assertJsonMissingPath('data.result.analysis.frame_priorities');
    } elseif ($mode === 'older client') {
        $this->getJson('/api/v1/operations/' . $id)->assertOk()
            ->assertJsonPath('data.result.analysis.schema_version', PhotoAnalysisHandler::CONTEXT_OUTPUT_CONTRACT)
            ->assertJsonMissingPath('data.result.analysis.frame_priorities.0.reason');
    } elseif ($mode === 'reason client') {
        $this->getJson('/api/v1/operations/' . $id)->assertOk()
            ->assertJsonPath('data.result.analysis.schema_version', PhotoAnalysisHandler::POINT_REASONS_OUTPUT_CONTRACT)
            ->assertJsonPath('data.result.analysis.frame_priorities.0.reason', $answer['frame_priorities'][0]['reason'])
            ->assertJsonMissingPath('data.result.analysis.frame_priorities.0.point')
            ->assertJsonMissingPath('data.result.analysis.frame_priorities.0.tactics');
    } elseif ($valid) {
        $expectedPoints = match ($mode) {
            'off-water point', 'no verified water' => [],
            'mixed points' => [$answer['frame_priorities'][0]],
            default => $answer['frame_priorities'],
        };
        $this->getJson('/api/v1/operations/' . $id)->assertOk()
            ->assertJsonPath('data.result.analysis.schema_version', $output)
            ->assertJsonPath('data.result.analysis.casting_priorities', $answer['casting_priorities'])
            ->assertJsonPath('data.result.analysis.frame_priorities', $expectedPoints);
        if ($mode === 'frame tactics') {
            $this->getJson('/api/v1/operations/' . $id)->assertOk()
                ->assertJsonPath('data.result.analysis.recommendations.0.title', 'Shallow crankbait');
        }
    }
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe($valid ? 1 : 0);
})->with(['supported', 'unknown', 'duplicate', 'wrong selected priority', 'without projection', 'unobserved frame cell', 'legacy result', 'without advice', 'casting reason', 'frame reason', 'missing reason', 'older client', 'casting tactics', 'frame tactics', 'anchored point', 'mixed points', 'off-water point', 'no verified water', 'wrong point cell', 'unknown depth band', 'reason client']);

it('does not start or reserve for guests unverified accounts disabled analysis foreign media or scope mismatch', function (string $mode): void {
    $request = ['media_id' => $this->photo, 'language' => 'en'];
    $status = match ($mode) {
        'guest' => 401,
        'disabled' => 503,
        'foreign_media' => 404,
        default => 403,
    };
    match ($mode) {
        'guest' => $this->withoutHeader('Authorization'),
        'unverified' => DB::table('users')->where('id', $this->owner->id)->update(['email_verified_at' => null]),
        'disabled' => config(['photo_analysis.enabled' => false]),
        'foreign_media' => DB::table('media')->where('id', $this->photo)->update(['user_id' => User::factory()->create()->id]),
        'scope' => $this->withHeader('X-Account-Scope', str_repeat('0', 64)),
    };
    $this->postJson('/api/v1/photo-analysis', $request)->assertStatus($status);
    expect(Operation::count())->toBe(0)->and(DB::table('photo_analysis_inputs')->count())->toBe(0);
    expect(DB::table('quota_reservations')->count())->toBe(0);
    Http::assertNothingSent();
})->with(['guest', 'unverified', 'disabled', 'foreign_media', 'scope']);

it('requires an explicit durable intent and rejects extra client facts and invalid context before reservation', function (array $extra, string $key, int $status): void {
    $this->withHeader('Idempotency-Key', $key);
    $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en', ...$extra])->assertStatus($status);
    expect(Operation::count())->toBe(0)->and(DB::table('photo_analysis_inputs')->count())->toBe(0);
    Http::assertNothingSent();
})->with([
    'missing-key' => [[], '', 400],
    'invalid-key' => [[], 'bad', 400],
    'forged-facts' => [['facts' => ['depth' => 4]], 'place-analysis-fields-0001', 422],
    'client-grid' => [['grid' => 'geographic'], 'place-analysis-fields-0001', 422],
    'bad-language' => [['language' => 'fr'], 'place-analysis-fields-0001', 422],
    'bad-waterbody-id' => [['waterbody_id' => 'not-an-id'], 'place-analysis-fields-0001', 422],
    'missing-waterbody' => [['waterbody_id' => '11111111-1111-4111-8111-111111111111'], 'place-analysis-fields-0001', 404],
]);

it('requires an active entitlement and exact vision contracts before persisting a new intent', function (string $mode): void {
    if ($mode === 'quota') {
        DB::table('quota_balances')->where('user_id', $this->owner->id)->delete();
    } elseif ($mode === 'contract') {
        config(['ai.routes.PHOTO_ANALYSIS.primary_version' => 'not-configured/v1']);
    } else {
        app()->instance(AiTaskPlan::class, new class implements AiTaskPlan {
            public function configurations(AiTaskType $task): array
            {
                return [];
            }
        });
    }
    $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])->assertStatus($mode === 'quota' ? 429 : 503);
    expect(Operation::count())->toBe(0)->and(DB::table('photo_analysis_inputs')->count())->toBe(0);
    Http::assertNothingSent();
})->with(['quota', 'contract', 'empty-plan']);

it('rejects changed intent fields without silently creating a second analysis', function (): void {
    $request = ['media_id' => $this->photo, 'language' => 'en'];
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    foreach ([['language' => 'ru'], ['media_id' => (string) Str::uuid()], ['waterbody_id' => (string) Str::uuid()]] as $change) {
        $this->postJson('/api/v1/photo-analysis', [...$request, ...$change])->assertUnprocessable()->assertJsonPath('code', 'idempotency_key_reused');
    }
    expect(Operation::count())->toBe(1)->and(DB::table('photo_analysis_inputs')->count())->toBe(1);
    expect(Operation::first()->id)->toBe($id);
    Http::assertNothingSent();
});

it('rejects deleted sources before dispatch and hides cached results from a different owner', function (): void {
    Http::fake(['api.openai.com/*' => Http::response(placePhotoOpenAi(placePhotoAnswer()), 200)]);
    $request = ['media_id' => $this->photo, 'language' => 'en'];
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    $other = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', [
        'email' => $other->email, 'password' => 'password', 'device' => device(),
    ])->json('data.access_token')));
    $this->getJson('/api/v1/operations/' . $id)->assertNotFound();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', [
        'email' => $this->owner->email, 'password' => 'password', 'device' => device(),
    ])->json('data.access_token')));
    DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
    $this->getJson('/api/v1/operations/' . $id)->assertNotFound();
    Http::assertSentCount(1);
    $this->withHeader('Idempotency-Key', 'place-analysis-deleted-0002');
    $this->postJson('/api/v1/photo-analysis', $request)->assertNotFound();
});

it('returns a reserved unit when source eligibility or encrypted input changes before execution', function (string $mode): void {
    $id = $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    if ($mode === 'photo') {
        DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
    } elseif ($mode === 'cipher') {
        DB::table('photo_analysis_inputs')->where('operation_id', $id)->update(['input_ciphertext' => 'PRIVATE_CORRUPT_CIPHER']);
    } else {
        $operation = Operation::findOrFail($id);
        DB::table('operations')->where('id', $id)->update(['payload' => json_encode([...$operation->payload, 'language' => 'ru'], JSON_THROW_ON_ERROR)]);
    }
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    expect(DB::table('ai_budget_reservations')->count())->toBe(0);
    Http::assertNothingSent();
})->with(['photo', 'cipher', 'payload']);

it('rejects forged cells coordinates depths source references and malformed availability before committing a unit', function (string $mode): void {
    Http::fake(['api.openai.com/*' => function () use ($mode) {
        $answer = placePhotoAnswer();
        if ($mode === 'cell') {
            $answer['findings'][0]['cells'] = ['D1'];
        } elseif ($mode === 'geo') {
            $answer['findings'][0]['latitude'] = 58.0;
        } elseif ($mode === 'depth') {
            $answer['findings'][0]['depth_m'] = 4.0;
        } elseif ($mode === 'source') {
            $answer['recommendations'] = [[
                'id' => 'forged-source', 'title' => 'Synthetic claim', 'reason' => 'A claim without evidence.',
                'confidence' => null, 'source_ids' => ['invented-provider'], 'tackle_ids' => [], 'zone_ids' => [],
                'warnings' => [], 'fact_claim_ids' => [],
            ]];
        } elseif ($mode === 'claim') {
            $answer['fact_claims'] = [['id' => 'invented-depth', 'section' => 'depths', 'path' => '/mean_depth_m', 'value' => 4, 'source_ids' => ['invented-provider']]];
        } elseif ($mode === 'unavailable') {
            $answer['status'] = 'unavailable';
        } else {
            $answer['valid_until'] = '2026-12-04T12:00:00Z';
        }

        return Http::response(placePhotoOpenAi($answer), 200);
    }]);
    $id = $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    Http::assertSentCount(1);
})->with(['cell', 'geo', 'depth', 'source', 'claim', 'unavailable', 'validity']);

it('rejects source changes during paid execution without publishing a ready answer', function (): void {
    Http::fake(['api.openai.com/*' => function () {
        DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);

        return Http::response(placePhotoOpenAi(placePhotoAnswer()), 200);
    }]);
    $id = $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    Http::assertSentCount(1);
});

it('does not redispatch or fallback an uncertain image request and releases the user unit', function (string $mode): void {
    config(['ai.routes.PHOTO_ANALYSIS.fallback_version' => 'fallback/v1']);
    $calls = 0;
    Http::fake([
        'api.openai.com/*' => function () use ($mode, &$calls) {
            $calls++;
            if ($mode === 'timeout') {
                throw new Illuminate\Http\Client\ConnectionException('PRIVATE_PLACE_TRANSPORT_ERROR');
            }

            return Http::response(['invalid' => true], $mode === 'invalid-success' ? 200 : 503);
        },
        'api.anthropic.com/*' => function () use (&$calls) {
            $calls++;

            return Http::response(['invalid' => true], 503);
        },
    ]);
    $request = ['media_id' => $this->photo, 'language' => 'en'];
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    $operation = Operation::findOrFail($id);
    expect($operation->status)->toBe(OperationStatus::Failed);
    expect(json_encode($operation->error))->not->toContain('PRIVATE_PLACE_TRANSPORT_ERROR');
    $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->assertJsonPath('data.id', $id);
    (new RunOperation($id))->handle(app(OperationService::class));
    expect($calls)->toBe(1)->and(DB::table('ai_provider_calls')->count())->toBe(1);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
})->with(['timeout', 'server-error', 'invalid-success']);

it('settles known unsent calls without fabricated cost when source account or deadline changes at dispatch', function (string $change): void {
    $clock = 0.0;
    app()->instance(App\Shared\Contracts\Ai\AiGeneration::class, app()->make(App\Modules\Ai\Application\Generation\GenerationGateway::class, [
        'clock' => function () use (&$clock): float {
            return $clock;
        },
    ]));
    $changed = false;
    DB::listen(function (Illuminate\Database\Events\QueryExecuted $query) use (&$changed, $change, &$clock): void {
        if (! $changed && str_starts_with($query->sql, 'insert into "ai_provider_calls"')) {
            $changed = true;
            if ($change === 'deadline') {
                $clock = 100.0;
            } elseif ($change === 'photo') {
                DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
            } else {
                DB::table('users')->where('id', $this->owner->id)->update([$change => now()]);
            }
        }
    });
    $id = $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    expect($changed)->toBeTrue();
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    $call = DB::table('ai_provider_calls')->sole();
    expect($call->state)->toBe('not_sent')->and($call->cost_amount)->toBeNull()->and($call->usage_reported)->toBeFalse();
    $budget = DB::table('ai_budget_reservations')->sole();
    expect($budget->state)->toBe('settled')->and((float) $budget->charged)->toBe(0.0);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    Http::assertNothingSent();
})->with(['photo', 'blocked_at', 'deletion_scheduled_for', 'deadline']);

it('fails closed on tampered plaintext confidential operation output', function (): void {
    $id = $this->postJson('/api/v1/photo-analysis', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    DB::table('operations')->where('id', $id)->update([
        'status' => 'succeeded',
        'result' => json_encode(['analysis' => placePhotoAnswer(), 'task_version' => 'primary/v1'], JSON_THROW_ON_ERROR),
    ]);
    $this->getJson('/api/v1/operations/' . $id)->assertServiceUnavailable();
    Http::assertNothingSent();
});

it('generates current fishing advice without a photo using owned session, local depths and tackle', function (): void {
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $wire['session']['session']['owner_id'] = $this->owner->id;
    $session = $wire['session_id'];
    app(App\Modules\FishingSessions\Application\FishingHistory::class)->apply($this->owner->id, 'fishing_session', $session, null, $wire['session']);
    app(WaterbodyImporter::class)->import([json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[26, 58], [26.01, 58], [26.01, 58.01], [26, 58.01], [26, 58]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'live-fishing', 'kind' => 'lake', 'name' => 'Fixture Lake', 'area_m2' => 650000],
    ], JSON_THROW_ON_ERROR)]);
    $lake = WaterbodyId::for('hydrolakes-v10', 'live-fishing');
    $tackle = (string) Str::uuid();
    app()->instance(RecommendationWaterbodies::class, new class implements RecommendationWaterbodies {
        public function find(string $id): ?RecommendationWaterbody
        {
            return new RecommendationWaterbody(new GeoPoint(58, 26), [
                'waterbody' => FactSection::known(['name' => 'Fixture Lake', 'kind' => 'lake'], [['id' => 'catalogue']]),
                'depths' => FactSection::missing('global_depth_missing'),
            ]);
        }
    });
    $inventory = Mockery::mock(App\Shared\Contracts\Tackle\OwnedTackle::class);
    $inventory->shouldReceive('snapshot')->with($this->owner->id)->once()->andReturn(new App\Shared\Contracts\Tackle\TackleInventory([[
        'id' => $tackle, 'category' => 'lures', 'quantity' => 1,
        'working_depth_m' => ['min' => 1, 'max' => 2], 'name' => 'PRIVATE_TACKLE_NAME',
    ]]));
    $inventory->shouldReceive('eligible')->with($this->owner->id, $tackle)->andReturn(true);
    app()->instance(App\Shared\Contracts\Tackle\OwnedTackle::class, $inventory);
    $daily = Mockery::mock(App\Shared\Contracts\Recommendation\DailyFacts::class);
    $daily->shouldReceive('collect')->once()->andReturnUsing(function ($request) {
        expect($request->selectedPoint->latitude)->toBe(58.11);
        return ['sections' => [
            'weather' => FactSection::known(['hours' => [['time' => '2026-12-03T12:00:00Z', 'wind_speed_m_s' => 4.2]]], [['id' => 'weather']])->toArray($request->collectedAt),
            'astronomy' => FactSection::known(['moon_phase' => 'full_moon'], [['id' => 'astro']])->toArray($request->collectedAt),
        ], 'gaps' => []];
    });
    app()->instance(App\Shared\Contracts\Recommendation\DailyFacts::class, $daily);
    $manifest = AiGatewayFixture::manifest(AiTaskType::PhotoAnalysis);
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    $manifest['instructions'][0]['version'] = 'live-fixture/v1';
    $manifest['tasks'] = [[
        ...$manifest['tasks'][0], 'version' => 'live/v1', 'instruction_version' => 'live-fixture/v1',
        'input_contract_version' => PhotoAnalysisHandler::CONTEXT_INPUT_CONTRACT,
        'output_contract_version' => PhotoAnalysisHandler::CONTEXT_OUTPUT_CONTRACT,
    ]];
    AiGatewayFixture::register($manifest);
    config(['ai.routes.PHOTO_ANALYSIS.primary_version' => 'live/v1']);
    $request = [
        'session_id' => $session, 'waterbody_id' => $lake, 'language' => 'en', 'include_priorities' => true,
        'target_species' => 'Perca fluviatilis',
        'forecast_point' => ['latitude' => 58.11, 'longitude' => 26.01],
        'activity' => [['species' => 'Esox lucius', 'index' => 64.5, 'regional' => true, 'physiology' => ['temperature' => 0.7]]],
        'depth_bands' => [['from_m' => 20, 'to_m' => 40, 'min_m' => 1.1, 'max_m' => 2.4, 'cells' => 11]],
    ];
    Http::fake(['api.openai.com/*' => function ($http) use ($session, $tackle, $request) {
        $json = $http->data()['input'][1]['content'];
        expect($json)->toBeString()->not->toContain($session, $tackle, 'PRIVATE_TACKLE_NAME', '58.11');
        $input = json_decode($json, true, flags: JSON_THROW_ON_ERROR);
        expect($input['photos'])->toBe([])
            ->and($input['facts']['sections']['session']['data']['target_species'])->toBe('Perca fluviatilis')
            ->and($input['activity'])->toBe($request['activity'])
            ->and($input['facts']['sections']['local_depth']['data']['bands'])->toBe($request['depth_bands'])
            ->and($input['facts']['sections']['weather']['data']['hours'][0]['wind_speed_m_s'])->toBe(4.2)
            ->and($input['facts']['sections']['astronomy']['data']['moon_phase'])->toBe('full_moon')
            ->and($input['tackle'][0]['data']['working_depth_m'])->toBe(['min' => 1, 'max' => 2]);
        $answer = placePhotoAnswer($input['facts']['gaps']);
        $answer['schema_version'] = PhotoAnalysisHandler::CONTEXT_OUTPUT_CONTRACT;
        $answer['status'] = 'ok';
        $answer['data_quality'] = 'complete';
        $answer['findings'] = $answer['frame_priorities'] = $answer['casting_priorities'] = [];
        $answer['selected_casting_candidate'] = null;
        $answer['recommendations'] = [[
            'id' => 'first-cast', 'title' => 'Probe the 1–2 m layer', 'reason' => 'The working depth fits the nearest covered band.',
            'confidence' => null, 'source_ids' => [], 'tackle_ids' => ['tackle_1'], 'zone_ids' => [], 'warnings' => [], 'fact_claim_ids' => [],
        ]];
        return Http::response(placePhotoOpenAi($answer));
    }]);
    $this->postJson('/api/v1/photo-analysis', [...$request, 'media_id' => $this->photo])->assertNotFound();
    $this->postJson('/api/v1/photo-analysis', [...$request, 'forecast_point' => ['latitude' => 58.12345, 'longitude' => 26.01]])->assertUnprocessable();
    $id = $this->postJson('/api/v1/photo-analysis', $request)->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Succeeded, json_encode(Operation::findOrFail($id)->error));
    $this->getJson('/api/v1/operations/' . $id)->assertOk()
        ->assertJsonPath('data.result.media_id', null)
        ->assertJsonPath('data.result.analysis.status', 'partial')
        ->assertJsonPath('data.result.analysis.data_quality', 'partial')
        ->assertJsonPath('data.result.analysis.recommendations.0.tackle_ids.0', $tackle);
    Http::assertSentCount(1);
});
