<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Accounting\RequestJournal;
use App\Modules\Ai\Application\Generation\FallbackPolicies;
use App\Modules\Ai\Application\Generation\GenerationGateway;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture as GatewayFixture;

final class GatewayOperationFixture implements QuotaOperationHandler
{
    public function type(): string
    {
        return 'test.gateway-operation';
    }
    public function queue(): string
    {
        return 'ai';
    }
    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge('test.gateway-operation', 1);
    }
    public function handle(OperationContext $context): array
    {
        $result = app(AiGeneration::class)->generate(AiTaskType::SessionSummary, $context, Fixture::json(Fixture::input(AiTaskType::SessionSummary)));
        return ['answer' => $result->answer->json(), 'task_version' => $result->taskVersion];
    }
    public function validateResult(OperationContext $context, array $result): array
    {
        $configuration = app(AiTaskRegistry::class)->resolve(AiTaskType::SessionSummary, $result['task_version']);
        $checked = app(AiAnswerValidation::class)->validate($configuration, $context, Fixture::json(Fixture::input(AiTaskType::SessionSummary)), $result['answer']);
        return ['answer' => $checked->json()];
    }
}

it('keeps primary and fallback inside one operation and one quota lifecycle', function (bool $succeeds, bool $budgetBlocked): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    try {
        Queue::fake();
        GatewayFixture::register(GatewayFixture::manifest());
        config(['ai.routes.SESSION_SUMMARY' => GatewayFixture::policy()]);
        if ($budgetBlocked) {
            config(['ai.budget.daily' => '0']);
        }
        $primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
        $fallback = new AiGatewayAdapter('fixture-fallback', static function () use ($succeeds): AiModelReply {
            if (! $succeeds) {
                throw new AiCallFailure();
            }
            return new AiModelReply(GatewayFixture::output());
        });
        app()->instance(AiGeneration::class, new GenerationGateway(
            app(FallbackPolicies::class),
            app(AiTaskRegistry::class),
            new ModelAdapters([$primary, $fallback]),
            app(AiJsonContracts::class),
            app(AiAnswerValidation::class),
            app(ReferenceChecks::class),
            app(RequestJournal::class),
            app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
            app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
        ));
        app()->tag([GatewayOperationFixture::class], OperationHandler::TAG);
        $user = User::factory()->create();
        $quotas = app(QuotaService::class);
        $quotas->allocate(
            (string) Str::uuid(),
            $user->id,
            'test.gateway-operation',
            1,
            new DateTimeImmutable('2026-12-01T00:00:00Z'),
            new DateTimeImmutable('2026-12-02T00:00:00Z'),
        );
        $requestKey = (string) Str::uuid();
        $operation = app(Operations::class)->start($user->id, 'test.gateway-operation', [], $requestKey);
        $job = new RunOperation($operation->id);
        $job->handle(app(OperationService::class));
        $job->handle(app(OperationService::class));
        $replay = app(Operations::class)->start($user->id, 'test.gateway-operation', [], $requestKey);
        $stored = Operation::query()->findOrFail($operation->id);
        expect($replay->id)->toBe($operation->id)->and($primary->calls)->toHaveCount($budgetBlocked ? 0 : 1)->and($fallback->calls)->toHaveCount($budgetBlocked ? 0 : 1)
            ->and($stored->attempts)->toBe(1)->and($stored->status)->toBe($succeeds ? OperationStatus::Succeeded : OperationStatus::Failed)
            ->and($quotas->reservation($user->id, $operation->id)->state)->toBe($succeeds ? QuotaState::Committed : QuotaState::Released)
            ->and($quotas->balancesFor($user->id)[0]->consumedUnits)->toBe($succeeds ? 1 : 0)
            ->and(DB::table('quota_reservations')->where('operation_id', $operation->id)->count())->toBe(1)
            ->and(DB::table('quota_ledger')->where('event', 'QUOTA_RESERVED')->count())->toBe(1);
        if (! $succeeds) {
            expect($stored->result)->toBeNull()->and($stored->error['code'])->toBe($budgetBlocked ? 'ai_budget_unavailable' : 'ai_provider_unavailable');
        }
    } finally {
        CarbonImmutable::setTestNow();
    }
})->with([[true, false], [false, false], [false, true]]);

it('reuses the checked result after a worker retry caused by operation storage failure', function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    try {
        Queue::fake();
        GatewayFixture::register(GatewayFixture::manifest());
        config(['ai.routes.SESSION_SUMMARY' => GatewayFixture::policy()]);
        $primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
        $usage = new App\Shared\Contracts\Ai\AiUsageReport([new App\Shared\Contracts\Ai\AiUsageUnit('output_tokens', 5, 'token')]);
        $fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply(GatewayFixture::output(), usage: $usage));
        app()->instance(AiGeneration::class, new GenerationGateway(
            app(FallbackPolicies::class),
            app(AiTaskRegistry::class),
            new ModelAdapters([$primary, $fallback]),
            app(AiJsonContracts::class),
            app(AiAnswerValidation::class),
            app(ReferenceChecks::class),
            app(RequestJournal::class),
            app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
            app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
        ));
        app()->tag([GatewayOperationFixture::class], OperationHandler::TAG);
        $user = User::factory()->create();
        $quotas = app(QuotaService::class);
        $quotas->allocate((string) Str::uuid(), $user->id, 'test.gateway-operation', 1, new DateTimeImmutable('2026-12-01Z'), new DateTimeImmutable('2026-12-02Z'));
        $operation = app(Operations::class)->start($user->id, 'test.gateway-operation', [], (string) Str::uuid());
        $failOnce = true;
        Operation::saving(function (Operation $row) use ($operation, &$failOnce): void {
            if ($row->id === $operation->id && $row->status === OperationStatus::Succeeded && $failOnce) {
                $failOnce = false;
                throw new RuntimeException('Fixture operation storage failure.');
            }
        });
        $job = new RunOperation($operation->id);
        expect(fn() => $job->handle(app(OperationService::class)))->toThrow(RuntimeException::class);
        expect($quotas->reservation($user->id, $operation->id)->state)->toBe(QuotaState::Processing);
        $job->handle(app(OperationService::class));
        expect(Operation::query()->findOrFail($operation->id)->status)->toBe(OperationStatus::Succeeded)
            ->and($primary->calls)->toHaveCount(1)->and($fallback->calls)->toHaveCount(1)
            ->and(DB::table('ai_provider_calls')->count())->toBe(2)->and(DB::table('ai_usage')->count())->toBe(1)
            ->and($quotas->balancesFor($user->id)[0]->consumedUnits)->toBe(1);
    } finally {
        Operation::flushEventListeners();
        CarbonImmutable::setTestNow();
    }
});
