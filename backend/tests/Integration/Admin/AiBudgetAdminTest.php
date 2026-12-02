<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Budgets\SpendingBudget;
use App\Shared\Contracts\Ai\AiBudgetUnavailable;
use App\Shared\Contracts\Ai\AiReportedCost;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\Support\AiGatewayFixture;

require_once dirname(__DIR__, 2) . '/Feature/Admin/helpers.php';

function adminBudgetSettings(string $daily = '2', string $monthly = '3', string $currency = 'USD'): array
{
    return ['enabled' => true, 'currency' => $currency, 'daily' => $daily, 'monthly' => $monthly, 'disabled_tasks' => [], 'estimates' => ['gateway-primary' => ['version' => 'operator-fixture/v1', 'ceiling' => '1']]];
}

beforeEach(function (): void {
    AiGatewayFixture::register(AiGatewayFixture::manifest());
    adminSignIn($this, makeAdmin());
    $this->configuration = app(AiTaskRegistry::class)->resolve(AiTaskType::SessionSummary, 'primary/v1');
});

it('commits versioned budget settings with optimistic conflict and valid zero blocking limits', function (): void {
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 0, 'settings' => adminBudgetSettings('9', '1'), 'reason' => 'Independent caps'])->assertOk()
        ->assertJsonPath('data.version', 1)->assertJsonPath('data.source', 'database')->assertJsonPath('data.settings.daily', '9')->assertJsonPath('data.settings.monthly', '1');
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 0, 'settings' => adminBudgetSettings('99'), 'reason' => 'Stale editor'])->assertConflict();
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 1, 'settings' => adminBudgetSettings('0', '0'), 'reason' => 'Block monetary exposure'])->assertOk()
        ->assertJsonPath('data.version', 2)->assertJsonPath('data.status.daily.exhausted', true);
    expect(fn() => app(SpendingBudget::class)->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    expect(DB::table('ai_budget_configurations')->count())->toBe(2)->and(DB::table('ai_budget_reservations')->count())->toBe(0);
    Http::assertNothingSent();
});

it('reads override estimates during admission and preserves currency locks and held exposure', function (): void {
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 0, 'settings' => adminBudgetSettings(), 'reason' => 'Operator limits'])->assertOk();
    $id = app(SpendingBudget::class)->reserve($this->configuration);
    expect(DB::table('ai_budget_reservations')->where('id', $id)->value('estimate_version'))->toBe('operator-fixture/v1');
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 1, 'settings' => adminBudgetSettings(currency: 'EUR'), 'reason' => 'Invalid currency switch'])->assertConflict();
    $disabled = ['enabled' => false, 'currency' => 'USD', 'daily' => null, 'monthly' => null, 'disabled_tasks' => [], 'estimates' => []];
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 1, 'settings' => $disabled, 'reason' => 'Pause budget configuration'])->assertOk()->assertJsonPath('data.status.configured', false);
    expect(DB::table('ai_budget_reservations')->where('id', $id)->value('state'))->toBe('held')
        ->and(DB::table('ai_budget_control')->where('id', 1)->value('currency'))->toBe('USD');
    expect(fn() => app(SpendingBudget::class)->reserve($this->configuration))->toThrow(AiBudgetUnavailable::class);
    Http::assertNothingSent();
});

it('rejects stale resume after a newer automatic financial stop', function (): void {
    $budget = app(SpendingBudget::class);
    $id = $budget->reserve($this->configuration);
    $budget->settle($id, new AiReportedCost('2000', 'USD'));
    $this->getJson('/admin-api/v1/ai/budget')->assertOk()->assertJsonPath('data.status.control.stopped', true)
        ->assertJsonPath('data.status.control.reason', 'estimate_exceeded')->assertJsonPath('data.status.control.version', 1);
    $this->postJson('/admin-api/v1/ai/budget/control', ['base_control_version' => 0, 'stopped' => false, 'reason' => 'Stale resume'])->assertConflict();
    $this->postJson('/admin-api/v1/ai/budget/control', ['base_control_version' => 1, 'stopped' => false, 'reason' => 'Reviewed financial stop'])->assertOk()
        ->assertJsonPath('data.status.control.stopped', false)->assertJsonPath('data.status.control.version', 2);
    $this->postJson('/admin-api/v1/ai/budget/control', ['base_control_version' => 2, 'stopped' => true, 'reason' => 'Manual emergency stop'])->assertOk()->assertJsonPath('data.status.control.version', 3);
    $this->postJson('/admin-api/v1/ai/budget/control', ['base_control_version' => 2, 'stopped' => false, 'reason' => 'Another stale resume'])->assertConflict();
    expect(DB::table('ai_budget_control')->where('id', 1)->value('stopped'))->toBeTrue();
    Http::assertNothingSent();
});

it('rejects malformed settings unknown keys and missing reasons without changing runtime configuration', function (): void {
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 0, 'settings' => adminBudgetSettings()])->assertStatus(422);
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 0, 'settings' => [...adminBudgetSettings(), 'api_key' => 'SECRET_CANARY'], 'reason' => 'Invalid field'])->assertStatus(422);
    $this->putJson('/admin-api/v1/ai/budget', ['base_version' => 0, 'settings' => [...adminBudgetSettings(), 'daily' => 1.5], 'reason' => 'Floating money rejected'])->assertStatus(422);
    expect(DB::table('ai_budget_configurations')->count())->toBe(0)->and(config('ai.routes'))->toBe([]);
});

it('reports exact task provider currency totals without multiplying costs by usage meters or exposing private identifiers', function (): void {
    $user = App\Modules\Auth\Domain\Models\User::factory()->create();
    $requests = [];
    foreach (range(0, 1) as $index) {
        $operation = App\Shared\Infrastructure\Operations\Operation::query()->create(['user_id' => $user->id, 'type' => 'test.admin.usage', 'status' => App\Shared\Contracts\Operations\OperationStatus::Running, 'payload' => ['private' => 'PRIVATE_INPUT_CANARY']]);
        $id = (string) Illuminate\Support\Str::uuid();
        DB::table('ai_requests')->insert(['id' => $id, 'operation_id' => $operation->id, 'user_id' => $user->id, 'task_type' => 'SESSION_SUMMARY', 'input_sha256' => str_repeat('a', 64), 'state' => 'running', 'created_at' => '2026-12-01T12:00:00Z']);
        $requests[] = $id;
    }
    $calls = [];
    foreach ([['0.1', 'USD', true], [null, null, false], ['0.2', 'EUR', true]] as $index => [$amount, $currency, $reported]) {
        $id = (string) Illuminate\Support\Str::uuid();
        DB::table('ai_provider_calls')->insert(['id' => $id, 'request_id' => $requests[$index < 2 ? 0 : 1], 'position' => $index < 2 ? $index + 1 : 1,
            'provider' => 'fixture-primary', 'model_key' => 'gateway-primary', 'remote_model' => 'PRIVATE_REMOTE_CANARY', 'task_version' => 'primary/v1', 'instruction_version' => 'gateway/v1',
            'instruction_sha256' => str_repeat('a', 64), 'input_contract_version' => 'ai-input/v1', 'output_contract_version' => 'ai-output/v2', 'max_output_tokens' => 1,
            'idempotency_key' => str_repeat(dechex($index + 1), 64), 'state' => 'accepted', 'usage_reported' => $reported, 'cost_amount' => $amount, 'cost_currency' => $currency, 'started_at' => '2026-12-01T12:00:00Z']);
        $calls[] = $id;
    }
    foreach ([['input_tokens', 100], ['cached_input_tokens', 80], ['output_tokens', 10]] as [$meter, $quantity]) {
        DB::table('ai_usage')->insert(['id' => (string) Illuminate\Support\Str::uuid(), 'call_id' => $calls[0], 'meter' => $meter, 'quantity' => $quantity, 'unit' => 'token', 'created_at' => '2026-12-01T12:00:00Z']);
    }
    $response = $this->getJson('/admin-api/v1/ai/usage?from=2026-12-01&until=2026-12-02')->assertOk()
        ->assertJsonPath('data.calls_by_task_provider.0.calls', '3')->assertJsonPath('data.calls_by_task_provider.0.unknown_cost_calls', '1')->assertJsonPath('data.calls_by_task_provider.0.unknown_usage_calls', '1');
    $costs = collect($response->json('data.costs_by_task_provider'))->keyBy('currency');
    expect($costs['USD']['reported_amount'])->toBe('0.100000000000000000000000')->and($costs['USD']['reported_calls'])->toBe('1')
        ->and($costs['EUR']['reported_amount'])->toBe('0.200000000000000000000000');
    expect($response->getContent())->not->toContain($user->id, $requests[0], 'PRIVATE_', 'provider_request_id', 'input_sha256');
    expect(collect($response->json('data.usage_by_task_provider'))->keyBy('meter')['input_tokens']['quantity'])->toBe('100');
    Http::assertNothingSent();
});
