<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Accounting\RequestJournal;
use App\Modules\Ai\Application\Budgets\SpendingBudget;
use App\Modules\Ai\Application\Generation\FallbackPolicies;
use App\Modules\Ai\Application\Generation\GenerationGateway;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiDisclosureUnavailable;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Tests\Support\AiContractFixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    AiGatewayFixture::register(AiGatewayFixture::manifest());
    config(['ai.routes.SESSION_SUMMARY' => AiGatewayFixture::policy()]);
    $this->user = User::factory()->create();
    $operation = Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.disclosure', 'status' => OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($operation->id, $this->user->id, []);
    $this->input = AiContractFixture::input(AiTaskType::SessionSummary);
    $this->input['facts']['sections']['profile'] = ['status' => 'available', 'data' => ['experience' => 'beginner', 'email' => 'PRIVATE_CANARY@example.invalid',
        'access_token' => 'PRIVATE_CANARY_TOKEN', 'coordinates' => ['latitude' => 61.123456, 'longitude' => 24.123456]],
        'sources' => [['id' => 'PRIVATE_CANARY_SOURCE', 'url' => 'https://example.invalid/?token=PRIVATE_CANARY']],
        'expires_at' => null, 'stale' => false, 'reason' => null];
    $this->answer = json_decode(AiGatewayFixture::output(), true, flags: JSON_THROW_ON_ERROR);
    $this->answer['recommendations'][0]['source_ids'] = ['source_1'];
    $this->answer['recommendations'][0]['fact_claim_ids'] = ['experience'];
    $this->answer['fact_claims'] = [['id' => 'experience', 'section' => 'profile', 'path' => '/experience', 'value' => 'beginner', 'source_ids' => ['source_1']]];
    $answer = $this->answer;
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn(AiModelCall $call) => new AiModelReply(AiContractFixture::json($answer)));
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn(AiModelCall $call) => new AiModelReply(AiContractFixture::json($answer)));
    $this->generate = fn() => (new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([$this->primary, $this->fallback]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        app(SpendingBudget::class),
        app(InputDisclosure::class),
    ))
        ->generate(AiTaskType::SessionSummary, $this->context, AiContractFixture::json($this->input));
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
    unset($this->generate, $this->primary, $this->fallback);
});

it('sends a positive projection to both models and validates restored claims against original facts', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $result = ($this->generate)();
    $wire = $this->primary->calls[0]->inputJson;
    expect($result->usedFallback)->toBeTrue()->and($wire)->toBe($this->fallback->calls[0]->inputJson)
        ->not->toContain('PRIVATE_CANARY', 'coordinates', '61.123456', $this->user->id, $this->context->operationId)
        ->and(json_decode($result->answer->json(), true, flags: JSON_THROW_ON_ERROR)['fact_claims'][0]['source_ids'])->toBe(['PRIVATE_CANARY_SOURCE'])
        ->and($result->answer->inputSha256)->toBe(hash('sha256', AiContractFixture::json($this->input)));
    expect(DB::table('ai_requests')->value('plan_snapshot'))->toContain(InputDisclosure::VERSION);
    expect(($this->generate)()->replayed)->toBeTrue()->and($this->fallback->calls)->toHaveCount(1);
});

it('blocks unreviewed or invalid disclosures before monetary reservation and transport', function (string $mode): void {
    if ($mode === 'context') {
        $this->input['constraints'] = [['id' => 'constraint', 'data' => ['payment' => 'PRIVATE_CANARY'], 'source_ids' => []]];
    } elseif ($mode === 'typed') {
        $this->input['facts']['sections']['profile']['data']['experience'] = 'PRIVATE_CANARY_TOKEN';
    } else {
        $this->input['facts']['sections']['regulations'] = ['status' => 'available', 'data' => ['raw' => 'PRIVATE_CANARY'], 'sources' => [['id' => 'private']], 'expires_at' => null, 'stale' => false, 'reason' => null];
        $this->input['facts']['gaps'] = [];
    }
    expect(fn() => ($this->generate)())->toThrow(AiDisclosureUnavailable::class);
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([])
        ->and(DB::table('ai_budget_reservations')->count())->toBe(0)->and(DB::table('ai_provider_calls')->count())->toBe(0)
        ->and(DB::table('ai_requests')->value('error_code'))->toBe('ai_disclosure_unavailable');
})->with(['context', 'typed', 'unreviewed-section']);
