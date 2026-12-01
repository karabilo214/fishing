<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Quota\Events\QuotaConsumed;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;

final class AiEvidenceOperationFixture implements QuotaOperationHandler
{
    public function type(): string
    {
        return 'test.ai-validation';
    }
    public function queue(): string
    {
        return 'default';
    }
    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge('test.ai-validation', 1);
    }
    public function handle(OperationContext $context): array
    {
        $output = Fixture::output(AiTaskType::SessionSummary);
        $output['schema_version'] = 'ai-output/v2';
        $output['fact_claims'] = [];
        $output['recommendations'][0]['fact_claim_ids'] = [];
        $output['recommendations'][0]['source_ids'] = ['invented-source'];
        $output['recommendations'][0]['reason'] = 'Do not expose this model text.';
        return ['answer' => Fixture::json($output)];
    }
    public function validateResult(OperationContext $context, array $result): array
    {
        $checked = app(AiAnswerValidation::class)->validate(
            Fixture::configuration(AiTaskType::SessionSummary, output: 'ai-output/v2'),
            $context,
            Fixture::json(Fixture::input(AiTaskType::SessionSummary)),
            $result['answer'],
        );
        return ['answer' => $checked->json()];
    }
}

it('rejects an unsupported citation without publishing the model result or consuming quota', function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    try {
        Queue::fake();
        Event::fake([QuotaConsumed::class]);
        $user = User::factory()->create();
        $quotas = app(QuotaService::class);
        $quotas->allocate(
            (string) Str::uuid(),
            $user->id,
            'test.ai-validation',
            1,
            new DateTimeImmutable('2026-12-01T00:00:00Z'),
            new DateTimeImmutable('2026-12-02T00:00:00Z'),
        );
        app()->tag([AiEvidenceOperationFixture::class], OperationHandler::TAG);
        $operation = app(Operations::class)->start($user->id, 'test.ai-validation', [], (string) Str::uuid());
        (new RunOperation($operation->id))->handle(app(OperationService::class));
        $stored = Operation::query()->findOrFail($operation->id);
        expect($stored->status)->toBe(OperationStatus::Failed)->and($stored->result)->toBeNull()
            ->and($stored->attempts)->toBe(1)->and($stored->error['code'])->toBe('ai_response_invalid')
            ->and(json_encode($stored->error, JSON_THROW_ON_ERROR))->not->toContain('Do not expose', 'invented-source')
            ->and($quotas->balancesFor($user->id)[0]->availableUnits())->toBe(1)
            ->and($quotas->reservation($user->id, $operation->id)->state)->toBe(QuotaState::Released);
        Event::assertNotDispatched(QuotaConsumed::class);
    } finally {
        CarbonImmutable::setTestNow();
    }
});
