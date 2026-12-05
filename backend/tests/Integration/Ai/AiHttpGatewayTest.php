<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture;
use Tests\Support\AiGatewayFixture;

final class HttpGatewayOperation implements QuotaOperationHandler
{
    public function type(): string
    {
        return 'test.http-gateway';
    }
    public function queue(): string
    {
        return 'ai';
    }
    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge('test.http-gateway', 1);
    }
    public function handle(OperationContext $context): array
    {
        $result = app(AiGeneration::class)->generate(AiTaskType::SessionSummary, $context, AiContractFixture::json(AiContractFixture::input(AiTaskType::SessionSummary)));
        return ['answer' => $result->answer->json(), 'task_version' => $result->taskVersion];
    }
    public function validateResult(OperationContext $context, array $result): array
    {
        $c = app(AiTaskRegistry::class)->resolve(AiTaskType::SessionSummary, $result['task_version']);
        $checked = app(AiAnswerValidation::class)->validate($c, $context, AiContractFixture::json(AiContractFixture::input(AiTaskType::SessionSummary)), $result['answer']);
        return ['answer' => $checked->json()];
    }
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    $manifest = AiGatewayFixture::manifest();
    $manifest['models'][0]['provider'] = 'openai';
    $manifest['models'][1]['provider'] = 'anthropic';
    AiGatewayFixture::register($manifest);
    config(['ai.routes.SESSION_SUMMARY' => AiGatewayFixture::policy(),
        'ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_OPENAI_KEY'],
        'ai.providers.anthropic' => ['enabled' => true, 'api_key' => 'SYNTHETIC_ANTHROPIC_KEY']]);
    Http::preventStrayRequests();
    Queue::fake();
    app()->tag([HttpGatewayOperation::class], OperationHandler::TAG);
    $this->user = User::factory()->create();
    $this->quota = app(QuotaService::class);
    $this->quota->allocate((string) Str::uuid(), $this->user->id, 'test.http-gateway', 1, new DateTimeImmutable('2026-12-01T00:00:00Z'), new DateTimeImmutable('2026-12-02T00:00:00Z'));
    $this->operation = app(Operations::class)->start($this->user->id, 'test.http-gateway', [], (string) Str::uuid());
    $this->run = function (): Operation {
        (new RunOperation($this->operation->id))->handle(app(OperationService::class));
        return Operation::query()->findOrFail($this->operation->id);
    };
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
    unset($this->run);
});

it('uses actual HTTP adapters inside the journal budget and single user quota lifecycle', function (): void {
    Http::fake([
        'api.openai.com/*' => Http::response(['error' => ['message' => 'CANARY_ERROR'], 'usage' => ['input_tokens' => 12]], 503, ['x-request-id' => 'req_primary']),
        'api.anthropic.com/*' => Http::response(['type' => 'message', 'role' => 'assistant', 'stop_reason' => 'end_turn',
            'content' => [['type' => 'text', 'text' => AiGatewayFixture::output()]], 'usage' => ['input_tokens' => 13, 'output_tokens' => 7]], 200, ['request-id' => 'req_fallback']),
    ]);
    $operation = ($this->run)();
    expect($operation->status->value)->toBe('succeeded')->and($this->quota->reservation($this->user->id, $operation->id)->state)->toBe(QuotaState::Committed)
        ->and($this->quota->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1)
        ->and(DB::table('ai_provider_calls')->count())->toBe(2)->and(DB::table('ai_usage')->count())->toBe(3)
        ->and(DB::table('ai_budget_reservations')->count())->toBe(2)->and(DB::table('ai_budget_reservations')->where('state', 'uncertain')->count())->toBe(2)
        ->and(DB::table('ai_provider_calls')->whereNotNull('cost_amount')->count())->toBe(0);
    $plan = json_decode(DB::table('ai_requests')->value('plan_snapshot'), true, flags: JSON_THROW_ON_ERROR);
    expect($plan['candidates'][0]['adapter_revision'])->toBe('openai-responses/v2')
        ->and($plan['candidates'][1]['adapter_revision'])->toBe('anthropic-messages/2026-10-21/v2');
    ($this->run)();
    Http::assertSentCount(2);
    expect(DB::table('ai_provider_calls')->count())->toBe(2)->and(DB::table('quota_ledger')->where('event', 'QUOTA_RESERVED')->count())->toBe(1);
});

it('never routes explicit refusals or ambiguous client errors through the fallback and returns the quota', function (bool $explicit): void {
    $body = $explicit ? ['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant',
        'content' => [['type' => 'refusal', 'refusal' => 'CANARY_REFUSAL']]]], 'usage' => ['output_tokens' => 2]]
        : ['error' => ['message' => 'CANARY_AMBIGUOUS_POLICY_OR_CONFIG'], 'usage' => ['input_tokens' => 3]];
    Http::fake(['api.openai.com/*' => Http::response($body, $explicit ? 200 : 400)]);
    $operation = ($this->run)();
    expect($operation->status->value)->toBe('failed')->and($operation->result)->toBeNull()
        ->and($operation->error['code'])->toBe($explicit ? 'ai_request_refused' : 'ai_provider_unavailable')
        ->and($this->quota->reservation($this->user->id, $operation->id)->state)->toBe(QuotaState::Released)
        ->and(DB::table('ai_provider_calls')->count())->toBe(1)->and(DB::table('ai_usage')->count())->toBe(1)
        ->and(DB::table('ai_budget_reservations')->count())->toBe(1);
    Http::assertSentCount(1);
})->with([true, false]);

it('skips disabled providers before money and HTTP and allows the explicitly configured reserve', function (bool $fallbackEnabled): void {
    config(['ai.providers.openai.enabled' => false, 'ai.providers.anthropic.enabled' => $fallbackEnabled]);
    expect(app(ModelAdapters::class)->for('openai'))->toBeNull();
    Http::fake(['api.anthropic.com/*' => Http::response(['type' => 'message', 'role' => 'assistant', 'stop_reason' => 'end_turn',
        'content' => [['type' => 'text', 'text' => AiGatewayFixture::output()]]])]);
    $operation = ($this->run)();
    expect($operation->status->value)->toBe($fallbackEnabled ? 'succeeded' : 'failed')
        ->and(DB::table('ai_provider_calls')->count())->toBe($fallbackEnabled ? 1 : 0)
        ->and(DB::table('ai_budget_reservations')->count())->toBe($fallbackEnabled ? 1 : 0);
    Http::assertSentCount($fallbackEnabled ? 1 : 0);
})->with([true, false]);

it('still validates JSON content from both HTTP providers rather than trusting their envelope', function (): void {
    $invalid = json_decode(AiGatewayFixture::output(), true, flags: JSON_THROW_ON_ERROR);
    $invalid['data_quality'] = 'complete';
    Http::fake([
        'api.openai.com/*' => Http::response(['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'output_text', 'text' => json_encode($invalid, JSON_THROW_ON_ERROR)]]]]]),
        'api.anthropic.com/*' => Http::response(['type' => 'message', 'role' => 'assistant', 'stop_reason' => 'end_turn', 'content' => [['type' => 'text', 'text' => AiGatewayFixture::output()]]]),
    ]);
    $operation = ($this->run)();
    expect($operation->status->value)->toBe('succeeded')->and(DB::table('ai_provider_calls')->orderBy('position')->pluck('state')->all())->toBe(['rejected', 'accepted']);
    Http::assertSentCount(2);
});

it('skips an open AI circuit before HTTP and settles the unused budget at zero', function (): void {
    Http::fake([
        'api.openai.com/*' => Http::response(['error' => ['message' => 'SYNTHETIC_OUTAGE']], 503),
        'api.anthropic.com/*' => Http::response(['type' => 'message', 'role' => 'assistant', 'stop_reason' => 'end_turn',
            'content' => [['type' => 'text', 'text' => AiGatewayFixture::output()]]]),
    ]);
    $circuit = app(App\Shared\Contracts\Providers\ProviderCircuit::class);
    $transport = app(App\Modules\Ai\Infrastructure\Http\AiHttpTransport::class);
    $failures = config()->integer('providers.circuit.failure_threshold');
    for ($attempt = 0; $attempt < $failures; $attempt++) {
        $transport->post('https://api.openai.com/v1/responses', [], [], 1, 'x-request-id');
    }
    expect($circuit->isOpen('ai:openai'))->toBeTrue();

    $operation = ($this->run)();
    expect($operation->status->value)->toBe('succeeded')
        ->and(DB::table('ai_provider_calls')->orderBy('position')->pluck('state')->all())->toBe(['not_sent', 'accepted'])
        ->and(DB::table('ai_budget_reservations')->where('state', 'settled')->where('charged', 0)->count())->toBe(1);
    Http::assertSentCount($failures + 1);
});

it('bounds pending AI operations without rejecting the same request or reserving quota again', function (): void {
    config(['workloads.ai_pending_and_running_limit' => 2]);
    $type = 'test.http-gateway';
    $service = app(Operations::class);
    $secondUser = User::factory()->create();
    $this->quota->allocate((string) Str::uuid(), $secondUser->id, $type, 2, new DateTimeImmutable('2026-12-01T00:00:00Z'), new DateTimeImmutable('2026-12-02T00:00:00Z'));
    $key = (string) Str::uuid();
    $second = $service->start($secondUser->id, $type, [], $key);
    expect($service->start($secondUser->id, $type, [], $key)->id)->toBe($second->id);
    expect(fn() => $service->start($secondUser->id, $type, [], (string) Str::uuid()))
        ->toThrow(App\Shared\Exceptions\ApiException::class, 'Service unavailable');
    expect(Operation::query()->where('type', $type)->count())->toBe(2)
        ->and(DB::table('quota_ledger')->where('event', 'QUOTA_RESERVED')->count())->toBe(2);
});
