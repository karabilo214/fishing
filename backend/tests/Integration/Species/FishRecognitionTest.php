<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Modules\Quota\Application\QuotaService;
use App\Modules\Species\Application\Recognition\RecognitionHandler;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Tests\Support\AiGatewayFixture;

function fishRecognitionAnswer(): string
{
    $answer = json_decode(AiGatewayFixture::output(AiTaskType::FishRecognition), true, flags: JSON_THROW_ON_ERROR);
    $answer['schema_version'] = 'ai-fish-recognition-output/v1';
    $answer['identification'] = ['scientific_name' => 'Perca exemplar1','confidence' => 0.5,'visible_features' => ['PRIVATE_FISH_CANARY']];
    $answer['alternatives'] = [['scientific_name' => 'Unknownus exemplaris','confidence' => null,'visible_features' => []]];
    $answer['length'] = ['lower_m' => 0.1,'upper_m' => 0.2,'confidence' => 0.3,'reason' => 'Approximate visual range.'];
    $answer['weight'] = ['lower_kg' => 0.1,'upper_kg' => 0.2,'confidence' => null,'reason' => 'Tentative visual proportions.'];
    $answer['missing_data'] = ['scale'];
    return json_encode($answer, JSON_THROW_ON_ERROR);
}
function fishRecognitionOpenAi(string $answer): array
{
    return ['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'output_text', 'text' => $answer]]]]];
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-03T12:00:00Z');
    Http::preventStrayRequests();
    Queue::fake();
    Storage::fake('media-private');
    $manifest = AiGatewayFixture::manifest(AiTaskType::FishRecognition);
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    foreach ($manifest['tasks'] as &$task) {
        $task['input_contract_version'] = 'ai-fish-recognition-input/v1';
        $task['output_contract_version'] = 'ai-fish-recognition-output/v1';
    } unset($task);
    $manifest['instructions'][0]['body'] = file_get_contents(base_path('app/Modules/Ai/Resources/instructions/v2/fish_recognition.txt'));
    AiGatewayFixture::register($manifest);
    config(['fish_recognition.enabled' => true, 'ai.routes.FISH_RECOGNITION' => [...AiGatewayFixture::policy(), 'fallback_version' => null],
        'ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_VISION_KEY'], 'ai.providers.anthropic' => ['enabled' => true, 'api_key' => 'SYNTHETIC_FALLBACK_KEY']]);
    $this->speciesFixture = Tests\Support\SpeciesSnapshotFixture::create(1);
    $importer = app(App\Modules\Species\Application\CatalogueImporter::class);
    $this->catalogueVersion = $importer->publish($importer->prepare($this->speciesFixture->source, $this->speciesFixture->sourceSha(), $this->speciesFixture->report, $this->speciesFixture->reportSha()))['version'];
    DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => true]);
    $this->owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $this->owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $this->photo = (string) Str::uuid();
    $image = imagecreatetruecolor(2048, 512);
    ob_start();
    imagejpeg($image, null, 100);
    $bytes = (string) ob_get_clean();
    unset($image);
    $clean = new CleanPhoto($bytes, 'image/jpeg', 2048, 512);
    app(MediaStore::class)->upload($this->owner->id, $this->photo, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $this->sourceSha = hash('sha256', $bytes);
    app(QuotaService::class)->allocate((string) Str::uuid(), $this->owner->id, RecognitionHandler::TYPE, 2, new DateTimeImmutable('2026-12-03T00:00:00Z'), new DateTimeImmutable('2026-12-04T00:00:00Z'));
});

it('sends one bounded inline image and returns an encrypted owner-scoped manually confirmed fish hypothesis once', function (): void {
    $captured = null;
    Http::fake(['api.openai.com/*' => function ($request) use (&$captured) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        $captured = $request->data();
        return Http::response(fishRecognitionOpenAi(fishRecognitionAnswer()), 200);
    }]);
    $this->withHeader('Idempotency-Key', 'recognition-fixture-0001');
    $started = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted();
    $id = $started->json('data.id');
    $operation = Operation::findOrFail($id);
    expect($operation->type)->toBe(RecognitionHandler::TYPE);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    $operation->refresh();
    expect($operation->status)->toBe(OperationStatus::Succeeded, json_encode(['error' => $operation->error, 'wire_calls' => Http::recorded()->count()]));
    $ready = $this->getJson('/api/v1/operations/' . $id)->assertOk()->assertHeader('Cache-Control', 'no-store, private')->assertJsonPath('data.result.resolved_species.identification.match_status', 'exact')->assertJsonPath('data.result.source_sha256', $this->sourceSha)->assertJsonPath('data.result.quota_units', 1);
    expect(DB::table('operations')->where('id', $id)->value('result'))->not->toContain('PRIVATE_FISH_CANARY');
    expect(DB::table('fish_recognition_inputs')->where('operation_id', $id)->value('input_ciphertext'))->not->toContain($this->photo);
    expect(DB::table('user_tackle')->count())->toBe(0);
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->assertJsonPath('data.id', $id);
    $this->getJson('/api/v1/operations/' . $id)->assertOk();
    Http::assertSentCount(1);
    $parts = $captured['input'][1]['content'];
    expect($parts[0]['text'])->not->toContain($this->owner->id, $this->photo, $this->sourceSha);
    expect($parts[1]['type'])->toBe('input_image');
    expect($parts[1]['image_url'])->toStartWith('data:image/jpeg;base64,');
    $image = base64_decode(explode(',', $parts[1]['image_url'], 2)[1], true);
    $info = getimagesizefromstring($image);
    expect([$info[0], $info[1]])->toBe([1024, 256]);
    DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
    $this->getJson('/api/v1/operations/' . $id)->assertNotFound();
    Http::assertSentCount(1);
});

it('fails closed before dispatch for deleted sources and rejects a tampered plaintext confidential result', function (): void {
    $this->withHeader('Idempotency-Key', 'recognition-fixture-0002');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    Http::assertNothingSent();
    DB::table('operations')->where('id', $id)->update(['status' => 'succeeded', 'result' => json_encode(['recognition' => ['identification' => ['scientific_name' => 'PRIVATE_CANARY']]])]);
    $this->getJson('/api/v1/operations/' . $id)->assertServiceUnavailable();
});

it('does not consume quota or call a provider for guests scope mismatch disabled recognition or missing entitlement', function (): void {
    $this->withHeader('Idempotency-Key', 'recognition-fixture-0003');
    config(['fish_recognition.enabled' => false]);
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertServiceUnavailable();
    config(['fish_recognition.enabled' => true]);
    $this->withHeader('X-Account-Scope', str_repeat('0', 64));
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertForbidden();
    $this->withoutHeader('X-Account-Scope');
    DB::table('quota_balances')->where('user_id', $this->owner->id)->delete();
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertStatus(429);
    $this->withoutHeader('Authorization');
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertUnauthorized();
    expect(DB::table('operations')->count())->toBe(0);
    Http::assertNothingSent();
});

it('does not fall back or redispatch an uncertain image request and returns the user unit', function (string $mode): void {
    config(['ai.routes.FISH_RECOGNITION.fallback_version' => 'fallback/v1']);
    $dispatches = 0;
    Http::fake([
        'api.openai.com/*' => static function () use ($mode, &$dispatches) {
            $dispatches++;
            if ($mode === 'timeout') {
                throw new Illuminate\Http\Client\ConnectionException('SYNTHETIC_UNCERTAIN_PRIVATE_CANARY');
            }
            return Http::response(['synthetic' => 'invalid'], match ($mode) {
                'server_error' => 503,
                'http_timeout' => 408,
                default => 200,
            });
        },
        'api.anthropic.com/*' => static function () use (&$dispatches) {
            $dispatches++;
            return Http::response(['synthetic' => 'unavailable'], 503);
        },
    ]);
    $this->withHeader('Idempotency-Key', 'recognition-uncertain-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    $operation = Operation::findOrFail($id);
    expect($operation->status)->toBe(OperationStatus::Failed);
    expect(json_encode($operation->error))->not->toContain('SYNTHETIC_UNCERTAIN_PRIVATE_CANARY');
    if ($mode !== 'timeout') {
        Http::assertSentCount(1);
    }
    expect($dispatches)->toBe(1);
    expect(DB::table('ai_provider_calls')->count())->toBe(1);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->assertJsonPath('data.id', $id);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect($dispatches)->toBe(1);
    expect(DB::table('ai_provider_calls')->count())->toBe(1);
})->with(['timeout', 'server_error', 'malformed_success', 'http_timeout']);

it('rejects exact-point measurement proposals and source changes during provider execution without storing a ready answer', function (bool $sourceChanged): void {
    Http::fake(['api.openai.com/*' => function () use ($sourceChanged) {
        $answer = json_decode(fishRecognitionAnswer(), true, flags: JSON_THROW_ON_ERROR);
        if ($sourceChanged) {
            DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
        } else {
            $answer['length']['upper_m'] = $answer['length']['lower_m'];
        }
        return Http::response(fishRecognitionOpenAi(json_encode($answer, JSON_THROW_ON_ERROR)), 200);
    }]);
    $this->withHeader('Idempotency-Key', 'recognition-invalid-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    Http::assertSentCount(1);
})->with([false, true]);

it('rejects foreign photos and unverified accounts and conflicts on changed durable request inputs', function (): void {
    $this->withHeader('Idempotency-Key', 'recognition-privacy-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'ru'])->assertStatus(422)->assertJsonPath('code', 'idempotency_key_reused');
    $this->withoutHeader('Idempotency-Key');
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertStatus(400);
    $this->withHeader('Idempotency-Key', 'recognition-privacy-0002');
    DB::table('media')->where('id', $this->photo)->update(['user_id' => User::factory()->create()->id]);
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertNotFound();
    DB::table('users')->where('id', $this->owner->id)->update(['email_verified_at' => null]);
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertForbidden();
    expect(Operation::count())->toBe(1);
    Http::assertNothingSent();
});

it('requires real adapter vision capability before reserving money despite model metadata', function (): void {
    $adapter = new class implements App\Shared\Contracts\Ai\AiModelAdapter {
        public function provider(): string
        {
            return 'openai';
        }
        public function revision(): string
        {
            return 'synthetic-text-only/v1';
        }
        public function available(): bool
        {
            return true;
        }
        public function generate(App\Shared\Contracts\Ai\AiModelCall $call): App\Shared\Contracts\Ai\AiModelReply
        {
            throw new LogicException('Text-only adapter must not receive an image.');
        }
    };
    app()->instance(App\Modules\Ai\Application\Generation\ModelAdapters::class, new App\Modules\Ai\Application\Generation\ModelAdapters([$adapter]));
    $this->withHeader('Idempotency-Key', 'recognition-text-only-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(DB::table('ai_budget_reservations')->count())->toBe(0)->and(DB::table('ai_provider_calls')->count())->toBe(0);
    Http::assertNothingSent();
});

it('cancels known unsent money and user units when eligibility or deadline changes after the call journal commit', function (string $change): void {
    $clock = 0.0;
    app()->instance(App\Shared\Contracts\Ai\AiGeneration::class, app()->make(App\Modules\Ai\Application\Generation\GenerationGateway::class, [
        'clock' => function () use (&$clock): float {
            return $clock;
        },
    ]));
    Http::fake(['api.openai.com/*' => Http::response(fishRecognitionOpenAi(fishRecognitionAnswer()), 200)]);
    $deleted = false;
    DB::listen(function (Illuminate\Database\Events\QueryExecuted $query) use (&$deleted, $change, &$clock): void {
        if (!$deleted && str_starts_with($query->sql, 'insert into "ai_provider_calls"')) {
            $deleted = true;
            if ($change === 'deadline') {
                $clock = 100.0;
            } elseif ($change === 'photo') {
                DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
            } else {
                DB::table('users')->where('id', $this->owner->id)->update([$change => now()]);
            }
        }
    });
    $this->withHeader('Idempotency-Key', 'recognition-pre-dispatch-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect($deleted)->toBeTrue();
    Http::assertNothingSent();
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    $call = DB::table('ai_provider_calls')->sole();
    expect($call->state)->toBe('not_sent')->and($call->cost_amount)->toBeNull()->and($call->usage_reported)->toBeFalse();
    $budget = DB::table('ai_budget_reservations')->sole();
    expect($budget->state)->toBe('settled')->and((float) $budget->charged)->toBe(0.0);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    $summary = app(App\Modules\Ai\Application\Accounting\UsageSummary::class);
    $from = new DateTimeImmutable('2026-12-03T00:00:00Z');
    $until = new DateTimeImmutable('2026-12-04T00:00:00Z');
    foreach ([$summary->between($from, $until)['calls'][0], $summary->byTaskAndProvider($from, $until)['calls_by_task_provider'][0]] as $row) {
        expect($row['state'])->toBe('not_sent')->and($row['calls'])->toBe('0')->and($row['unknown_cost_calls'])->toBe('0')->and($row['unknown_usage_calls'])->toBe('0');
    }
})->with(['photo', 'blocked_at', 'deletion_scheduled_for', 'deadline']);

it('releases an unsent vision reservation if the deadline expires while the budget is acquired', function (): void {
    $clock = 0.0;
    app()->instance(App\Shared\Contracts\Ai\AiGeneration::class, app()->make(App\Modules\Ai\Application\Generation\GenerationGateway::class, [
        'clock' => function () use (&$clock): float {
            return $clock;
        },
    ]));
    DB::listen(function (Illuminate\Database\Events\QueryExecuted $query) use (&$clock): void {
        if (str_starts_with($query->sql, 'insert into "ai_budget_reservations"')) {
            $clock = 100.0;
        }
    });
    $this->withHeader('Idempotency-Key', 'recognition-budget-deadline-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    Http::assertNothingSent();
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(DB::table('ai_provider_calls')->count())->toBe(0);
    $budget = DB::table('ai_budget_reservations')->sole();
    expect($budget->state)->toBe('settled')->and((float) $budget->charged)->toBe(0.0);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
});

it('normalizes a known reference across numeric forms and keeps free text only encrypted', function (): void {
    Http::fake(['api.openai.com/*' => Http::response(fishRecognitionOpenAi(fishRecognitionAnswer()), 200)]);
    $this->withHeader('Idempotency-Key', 'fish-reference-0001');
    $request = ['media_id' => $this->photo,'language' => 'en','reference' => ['description' => 'PRIVATE_REFERENCE_CANARY','length_m' => 1]];
    $id = $this->postJson('/api/v1/fish/recognize', $request)->assertAccepted()->json('data.id');
    expect(json_encode(Operation::findOrFail($id)->payload))->not->toContain('PRIVATE_REFERENCE_CANARY');
    expect(DB::table('fish_recognition_inputs')->where('operation_id', $id)->value('input_ciphertext'))->not->toContain('PRIVATE_REFERENCE_CANARY');
    $request['reference']['length_m'] = 1.0;
    $this->postJson('/api/v1/fish/recognize', $request)->assertAccepted()->assertJsonPath('data.id', $id);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Succeeded);
    $this->getJson('/api/v1/operations/' . $id)->assertOk()->assertJsonPath('data.result.legality.status', 'unknown')->assertJsonPath('data.result.resolved_species.alternatives.0.match_status', 'unmatched')->assertJsonPath('data.result.resolved_species.alternatives.0.species_id', null);
    $request['reference']['length_m'] = 2;
    $this->postJson('/api/v1/fish/recognize', $request)->assertStatus(422)->assertJsonPath('code', 'idempotency_key_reused');
    Http::assertSentCount(1);
});

it('rejects incomplete or invalid references before any source or quota operation', function (mixed $reference): void {
    $this->withHeader('Idempotency-Key', 'fish-invalid-reference-0001');
    $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo,'language' => 'en','reference' => $reference])->assertUnprocessable();
    expect(Operation::count())->toBe(0)->and(DB::table('ai_budget_reservations')->count())->toBe(0);
    Http::assertNothingSent();
})->with([ 'empty-array' => [[]], 'empty-object' => [(object) []], 'description-only' => [['description' => 'ruler']], 'length-only' => [['length_m' => 1]], 'space' => [['description' => '   ','length_m' => 1]], 'zero' => [['description' => 'ruler','length_m' => 0]], 'extra' => [['description' => 'ruler','length_m' => 1,'private' => 'no']] ]);

it('treats omitted and explicit null references as the same durable request', function (): void {
    $this->withHeader('Idempotency-Key', 'fish-null-reference-0001');
    $request = ['media_id' => $this->photo,'language' => 'en'];
    $id = $this->postJson('/api/v1/fish/recognize', $request)->assertAccepted()->json('data.id');
    $this->postJson('/api/v1/fish/recognize', [...$request,'reference' => null])->assertAccepted()->assertJsonPath('data.id', $id);
    expect(Operation::count())->toBe(1);
    Http::assertNothingSent();
});

it('keeps a pinned catalogue and blocks disabled catalogue dispatch and delivery', function (string $stage): void {
    Http::fake(['api.openai.com/*' => Http::response(fishRecognitionOpenAi(fishRecognitionAnswer()), 200)]);
    $this->withHeader('Idempotency-Key', 'fish-catalogue-guard-0001');
    $request = ['media_id' => $this->photo,'language' => 'en'];
    if ($stage === 'post') {
        DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => false]);
        $this->postJson('/api/v1/fish/recognize', $request)->assertServiceUnavailable();
        expect(Operation::count())->toBe(0);
        Http::assertNothingSent();
        return;
    }
    $id = $this->postJson('/api/v1/fish/recognize', $request)->assertAccepted()->json('data.id');
    if ($stage === 'before_wire') {
        $disabled = false;
        DB::listen(function (Illuminate\Database\Events\QueryExecuted $query) use (&$disabled): void {
            if (!$disabled && str_starts_with($query->sql, 'insert into "ai_provider_calls"')) {
                $disabled = true;
                DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => false]);
            }
        });
    }
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    if ($stage === 'before_wire') {
        expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed)->and(DB::table('ai_provider_calls')->sole()->state)->toBe('not_sent');
        Http::assertNothingSent();
        return;
    }
    $newFixture = Tests\Support\SpeciesSnapshotFixture::create(1, static function (array $raw): array {
        $raw['scientific_name'] = 'Perca renamed';
        foreach ($raw['source_records'] as &$source) {
            $source['scientific_name'] = 'Perca renamed';
            if ($source['provider'] === 'col') {
                $source['accepted_name'] = 'Perca renamed';
            }
        }unset($source);
        return $raw;
    });
    $importer = app(App\Modules\Species\Application\CatalogueImporter::class);
    $importer->publish($importer->prepare($newFixture->source, $newFixture->sourceSha(), $newFixture->report, $newFixture->reportSha()));
    $this->getJson('/api/v1/operations/' . $id)->assertOk()->assertJsonPath('data.result.resolved_species.catalogue_version', $this->catalogueVersion)->assertJsonPath('data.result.resolved_species.identification.match_status', 'exact');
    DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => false]);
    $this->getJson('/api/v1/operations/' . $id)->assertServiceUnavailable();
    Http::assertSentCount(1);
})->with(['post','before_wire','delivery']);

it('rejects invented identifiers facts laws and unavailable suggestions in fish output', function (string $field): void {
    Http::fake(['api.openai.com/*' => function () use ($field) {
        $answer = json_decode(fishRecognitionAnswer(), true, flags: JSON_THROW_ON_ERROR);
        if ($field === 'id') {
            $answer['identification']['species_id'] = $this->photo;
        } elseif ($field === 'law') {
            $answer['legality'] = ['status' => 'legal'];
        } elseif ($field === 'facts') {
            $answer['fact_claims'] = [['invented' => true]];
        } else {
            $answer['status'] = 'unavailable';
        }
        return Http::response(fishRecognitionOpenAi(json_encode($answer, JSON_THROW_ON_ERROR)), 200);
    }]);
    $this->withHeader('Idempotency-Key', 'fish-forbidden-output-0001');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo,'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
})->with(['id','law','facts','unavailable']);

it('fails closed without transport when the durable reference fingerprint is not a string', function (): void {
    $this->withHeader('Idempotency-Key', 'fish-ref-1');
    $id = $this->postJson('/api/v1/fish/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    $operation = Operation::findOrFail($id);
    $payload = $operation->payload;
    $payload['reference_hash'] = [];
    DB::table('operations')->where('id', $id)->update(['payload' => json_encode($payload, JSON_THROW_ON_ERROR)]);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect($operation->refresh()->status)->toBe(OperationStatus::Failed);
    expect(DB::table('ai_provider_calls')->count())->toBe(0)->and(DB::table('ai_budget_reservations')->count())->toBe(0);
    Http::assertNothingSent();
});
