<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Modules\Quota\Application\QuotaService;
use App\Modules\Tackle\Application\Recognition\RecognitionHandler;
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

function recognitionAnswer(): string
{
    $answer = json_decode(AiGatewayFixture::output(AiTaskType::TackleRecognition), true, flags: JSON_THROW_ON_ERROR);
    $answer['schema_version'] = 'ai-tackle-recognition-output/v1';
    $answer['proposed_fields'] = array_fill_keys(['category', 'name', 'type', 'color', 'length_m', 'weight_kg', 'size', 'material', 'manufacturer', 'model'], null);
    $answer['proposed_fields']['category'] = 'rods';
    $answer['proposed_fields']['name'] = 'PRIVATE_RECOGNITION_CANARY';
    $answer['missing_data'] = ['model'];
    return json_encode($answer, JSON_THROW_ON_ERROR);
}
function recognitionOpenAi(string $answer): array
{
    return ['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'output_text', 'text' => $answer]]]]];
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-03T12:00:00Z');
    Http::preventStrayRequests();
    Queue::fake();
    Storage::fake('media-private');
    $manifest = AiGatewayFixture::manifest(AiTaskType::TackleRecognition);
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    foreach ($manifest['tasks'] as &$task) {
        $task['input_contract_version'] = 'ai-tackle-recognition-input/v1';
        $task['output_contract_version'] = 'ai-tackle-recognition-output/v1';
    } unset($task);
    $manifest['instructions'][0]['body'] = file_get_contents(base_path('app/Modules/Ai/Resources/instructions/v2/tackle_recognition.txt'));
    AiGatewayFixture::register($manifest);
    config(['tackle.recognition_enabled' => true, 'ai.routes.TACKLE_RECOGNITION' => [...AiGatewayFixture::policy(), 'fallback_version' => null],
        'ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_VISION_KEY'], 'ai.providers.anthropic' => ['enabled' => true, 'api_key' => 'SYNTHETIC_FALLBACK_KEY']]);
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

it('sends one bounded inline image and returns an encrypted owner-scoped manually confirmed proposal once', function (): void {
    $captured = null;
    Http::fake(['api.openai.com/*' => function ($request) use (&$captured) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        $captured = $request->data();
        return Http::response(recognitionOpenAi(recognitionAnswer()), 200);
    }]);
    $this->withHeader('Idempotency-Key', 'recognition-fixture-0001');
    $started = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted();
    $id = $started->json('data.id');
    $operation = Operation::findOrFail($id);
    expect($operation->type)->toBe(RecognitionHandler::TYPE);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    $operation->refresh();
    expect($operation->status)->toBe(OperationStatus::Succeeded, json_encode(['error' => $operation->error, 'wire_calls' => Http::recorded()->count()]));
    $ready = $this->getJson('/api/v1/operations/' . $id)->assertOk()->assertHeader('Cache-Control', 'no-store, private')->assertJsonPath('data.result.recognition.proposed_fields.category', 'rods')->assertJsonPath('data.result.source_sha256', $this->sourceSha)->assertJsonPath('data.result.quota_units', 1);
    expect(DB::table('operations')->where('id', $id)->value('result'))->not->toContain('PRIVATE_RECOGNITION_CANARY');
    expect(DB::table('tackle_recognition_inputs')->where('operation_id', $id)->value('input_ciphertext'))->not->toContain($this->photo);
    expect(DB::table('user_tackle')->count())->toBe(0);
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->assertJsonPath('data.id', $id);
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
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    Http::assertNothingSent();
    DB::table('operations')->where('id', $id)->update(['status' => 'succeeded', 'result' => json_encode(['recognition' => ['proposed_fields' => ['name' => 'PRIVATE_CANARY']]])]);
    $this->getJson('/api/v1/operations/' . $id)->assertServiceUnavailable();
});

it('does not consume quota or call a provider for guests scope mismatch disabled recognition or missing entitlement', function (): void {
    $this->withHeader('Idempotency-Key', 'recognition-fixture-0003');
    config(['tackle.recognition_enabled' => false]);
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertServiceUnavailable();
    config(['tackle.recognition_enabled' => true]);
    $this->withHeader('X-Account-Scope', str_repeat('0', 64));
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertForbidden();
    $this->withoutHeader('X-Account-Scope');
    DB::table('quota_balances')->where('user_id', $this->owner->id)->delete();
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertStatus(429);
    $this->withoutHeader('Authorization');
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertUnauthorized();
    expect(DB::table('operations')->count())->toBe(0);
    Http::assertNothingSent();
});

it('does not fall back or redispatch an uncertain image request and returns the user unit', function (string $mode): void {
    config(['ai.routes.TACKLE_RECOGNITION.fallback_version' => 'fallback/v1']);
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
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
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
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->assertJsonPath('data.id', $id);
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect($dispatches)->toBe(1);
    expect(DB::table('ai_provider_calls')->count())->toBe(1);
})->with(['timeout', 'server_error', 'malformed_success', 'http_timeout']);

it('rejects malformed proposals and source changes during provider execution without storing a ready answer', function (bool $sourceChanged): void {
    Http::fake(['api.openai.com/*' => function () use ($sourceChanged) {
        $answer = json_decode(recognitionAnswer(), true, flags: JSON_THROW_ON_ERROR);
        if ($sourceChanged) {
            DB::table('media')->where('id', $this->photo)->update(['deleted' => true]);
        } else {
            $answer['proposed_fields']['quantity'] = 5;
        }
        return Http::response(recognitionOpenAi(json_encode($answer, JSON_THROW_ON_ERROR)), 200);
    }]);
    $this->withHeader('Idempotency-Key', 'recognition-invalid-0001');
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
    Http::assertSentCount(1);
})->with([false, true]);

it('rejects foreign photos and unverified accounts and conflicts on changed durable request inputs', function (): void {
    $this->withHeader('Idempotency-Key', 'recognition-privacy-0001');
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'ru'])->assertStatus(422)->assertJsonPath('code', 'idempotency_key_reused');
    $this->withoutHeader('Idempotency-Key');
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertStatus(400);
    $this->withHeader('Idempotency-Key', 'recognition-privacy-0002');
    DB::table('media')->where('id', $this->photo)->update(['user_id' => User::factory()->create()->id]);
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertNotFound();
    DB::table('users')->where('id', $this->owner->id)->update(['email_verified_at' => null]);
    $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertForbidden();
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
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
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
    Http::fake(['api.openai.com/*' => Http::response(recognitionOpenAi(recognitionAnswer()), 200)]);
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
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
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
    $id = $this->postJson('/api/v1/tackle/recognize', ['media_id' => $this->photo, 'language' => 'en'])->assertAccepted()->json('data.id');
    (new RunOperation($id))->handle(app(App\Shared\Infrastructure\Operations\OperationService::class));
    Http::assertNothingSent();
    expect(Operation::findOrFail($id)->status)->toBe(OperationStatus::Failed);
    expect(DB::table('ai_provider_calls')->count())->toBe(0);
    $budget = DB::table('ai_budget_reservations')->sole();
    expect($budget->state)->toBe('settled')->and((float) $budget->charged)->toBe(0.0);
    expect(app(QuotaService::class)->balancesFor($this->owner->id)[0]->consumedUnits)->toBe(0);
});
