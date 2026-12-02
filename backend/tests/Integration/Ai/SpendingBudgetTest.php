<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Accounting\RequestJournal;
use App\Modules\Ai\Application\Budgets\SpendingBudget;
use App\Modules\Ai\Application\Generation\FallbackPolicies;
use App\Modules\Ai\Application\Generation\GenerationGateway;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiBudgetUnavailable;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiReportedCost;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Tests\Support\AiContractFixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    AiGatewayFixture::register(AiGatewayFixture::manifest());
    config(['ai.routes.SESSION_SUMMARY' => AiGatewayFixture::policy(), 'ai.budget.daily' => '2', 'ai.budget.monthly' => '3',
        'ai.budget.estimates.gateway-primary.ceiling' => '1', 'ai.budget.estimates.gateway-fallback.ceiling' => '1']);
    $this->budget = app(SpendingBudget::class);
    $this->configuration = app(AiTaskRegistry::class)->resolve(AiTaskType::SessionSummary, 'primary/v1');
    $this->user = User::factory()->create();
    $operation = Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.budget', 'status' => OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($operation->id, $this->user->id, []);
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => new AiModelReply(AiGatewayFixture::output()));
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply(AiGatewayFixture::output()));
    $this->generate = fn() => (new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([$this->primary, $this->fallback]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        $this->budget,
        app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
    ))
        ->generate(AiTaskType::SessionSummary, $this->context, AiContractFixture::json(AiContractFixture::input(AiTaskType::SessionSummary)));
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
    unset($this->generate, $this->primary, $this->fallback);
});

it('rejects missing disabled or invalid monetary configuration before provider IO', function (string $key, mixed $value): void {
    config([$key => $value]);
    expect(fn() => ($this->generate)())->toThrow(AiBudgetUnavailable::class);
    expect($this->primary->calls)->toBe([])->and(DB::table('ai_provider_calls')->count())->toBe(0)
        ->and(DB::table('ai_budget_reservations')->count())->toBe(0);
})->with([
    ['ai.budget.enabled', false], ['ai.budget.currency', null], ['ai.budget.daily', 2], ['ai.budget.monthly', '-1'],
    ['ai.budget.estimates', []], ['ai.budget.estimates.gateway-primary.ceiling', '0'],
    ['ai.budget.estimates.gateway-primary.version', ''], ['ai.budget.disabled_tasks', ['SESSION_SUMMARY']],
]);

it('reserves exact decimals against both UTC calendar limits including equality', function (): void {
    config(['ai.budget.daily' => '0.000000000000000000000002', 'ai.budget.monthly' => '0.000000000000000000000003',
        'ai.budget.estimates.gateway-primary.ceiling' => '0.000000000000000000000001']);
    $this->budget->reserve($this->configuration);
    $this->budget->reserve($this->configuration);
    expect(fn() => $this->budget->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    CarbonImmutable::setTestNow('2026-12-02T00:00:00Z');
    $this->budget->reserve($this->configuration);
    expect(fn() => $this->budget->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    CarbonImmutable::setTestNow('2027-01-01T00:00:00Z');
    $this->budget->reserve($this->configuration);
    expect(DB::table('ai_budget_reservations')->count())->toBe(4);
});

it('keeps unknown spend but releases a reservation only for explicitly reported cost once', function (): void {
    $unknown = $this->budget->reserve($this->configuration);
    $this->budget->settle($unknown, null);
    $zero = $this->budget->reserve($this->configuration);
    $this->budget->settle($zero, new AiReportedCost('0', 'USD'));
    $this->budget->settle($unknown, new AiReportedCost('0', 'USD'));
    $this->budget->settle($zero, new AiReportedCost('10', 'USD'));
    expect($this->budget->status()['daily']['exposure'])->toBe('1.000000000000000000000000');
    expect(DB::table('ai_budget_reservations')->where('id', $unknown)->value('state'))->toBe('uncertain');
    $this->budget->reserve($this->configuration);
    expect(fn() => $this->budget->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
});

it('persists overrun or currency mismatch as an emergency stop', function (string $amount, string $currency, string $reason): void {
    $id = $this->budget->reserve($this->configuration);
    $this->budget->settle($id, new AiReportedCost($amount, $currency));
    expect($this->budget->status()['control']->reason)->toBe($reason);
    expect(fn() => $this->budget->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    expect(DB::table('ai_budget_reservations')->value('charged'))->toBe($currency === 'USD' ? '1.000000000000000000000001' : '1.000000000000000000000000');
})->with([['1.000000000000000000000001', 'USD', 'estimate_exceeded'], ['0', 'EUR', 'currency_mismatch']]);

it('charges primary failures and refuses fallback when its reservation cannot fit', function (): void {
    config(['ai.budget.daily' => '1']);
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    expect(fn() => ($this->generate)())->toThrow(AiBudgetUnavailable::class);
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toBe([])
        ->and(DB::table('ai_budget_reservations')->count())->toBe(1);
});

it('checks the persistent emergency switch between primary and fallback', function (): void {
    $budget = $this->budget;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($budget): never {
        $budget->stop(true);
        throw new AiCallFailure();
    });
    expect(fn() => ($this->generate)())->toThrow(AiBudgetUnavailable::class);
    expect($this->fallback->calls)->toBe([]);
});

it('replays a checked answer during an emergency stop without another reservation', function (): void {
    ($this->generate)();
    $this->budget->stop(true);
    expect(($this->generate)()->replayed)->toBeTrue()->and(DB::table('ai_budget_reservations')->count())->toBe(1);
});

it('retains exposure after a private account and all journals are removed', function (): void {
    ($this->generate)();
    DB::table('users')->where('id', $this->user->id)->delete();
    expect(DB::table('ai_requests')->count())->toBe(0)->and(DB::table('ai_budget_reservations')->count())->toBe(1)
        ->and($this->budget->status()['daily']['exposure'])->toBe('1.000000000000000000000000');
});

it('retains a committed reservation on an unexpected worker failure', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new LogicException('Worker interrupted'));
    expect(fn() => ($this->generate)())->toThrow(LogicException::class);
    expect(DB::table('ai_budget_reservations')->value('state'))->toBe('held');
    expect(fn() => ($this->generate)())->toThrow(App\Shared\Contracts\Ai\AiRequestIndeterminate::class);
    expect(DB::table('ai_budget_reservations')->count())->toBe(1);
});

it('exposes operator status stop and resume without resetting spend', function (): void {
    $this->budget->reserve($this->configuration);
    expect(Artisan::call('ai:budget', ['action' => 'stop']))->toBe(0);
    expect(fn() => $this->budget->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    expect(Artisan::call('ai:budget', ['action' => 'resume']))->toBe(0);
    $this->budget->reserve($this->configuration);
    expect(Artisan::call('ai:budget'))->toBe(0);
    expect(json_decode(Artisan::output(), true, flags: JSON_THROW_ON_ERROR)['daily']['exhausted'])->toBeTrue();
    expect(Artisan::call('ai:budget', ['action' => 'invalid']))->toBe(1);
});

it('commits monetary exposure in a separate database session before provider IO', function (): void {
    config(['database.connections.budget_probe' => config('database.connections.pgsql')]);
    $this->primary = new AiGatewayAdapter('fixture-primary', static function (): AiModelReply {
        $probe = DB::connection('budget_probe');
        expect($probe->table('ai_budget_reservations')->value('charged'))->toBe('1.000000000000000000000000');
        DB::disconnect('budget_probe');
        return new AiModelReply(AiGatewayFixture::output());
    });
    ($this->generate)();
});

it('rejects rewriting monetary history and refuses transactional reservations', function (): void {
    $id = $this->budget->reserve($this->configuration);
    expect(fn() => DB::transaction(fn() => $this->budget->reserve($this->configuration)))->toThrow(LogicException::class);
    expect(fn() => DB::table('ai_budget_reservations')->where('id', $id)->delete())->toThrow(Illuminate\Database\QueryException::class);
    expect(fn() => DB::table('ai_budget_reservations')->where('id', $id)->update(['ceiling' => '0.5']))->toThrow(Illuminate\Database\QueryException::class);
    $this->budget->settle($id, new AiReportedCost('0.5', 'USD'));
    expect(fn() => DB::table('ai_budget_reservations')->where('id', $id)->update(['charged' => '0']))->toThrow(Illuminate\Database\QueryException::class);
});

it('cannot reset exposure by changing the configured currency', function (): void {
    $this->budget->reserve($this->configuration);
    config(['ai.budget.currency' => 'EUR']);
    expect(fn() => $this->budget->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    expect($this->budget->status()['warnings'])->toContain('currency_mismatch');
});
