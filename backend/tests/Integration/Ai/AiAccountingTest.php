<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Accounting\RequestJournal;
use App\Modules\Ai\Application\Accounting\RequestSession;
use App\Modules\Ai\Application\Accounting\UsageSummary;
use App\Modules\Ai\Application\Generation\FallbackPolicies;
use App\Modules\Ai\Application\Generation\GenerationGateway;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use App\Shared\Contracts\Ai\AiReportedCost;
use App\Shared\Contracts\Ai\AiRequestBusy;
use App\Shared\Contracts\Ai\AiRequestConflict;
use App\Shared\Contracts\Ai\AiRequestIndeterminate;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Ai\AiUsageReport;
use App\Shared\Contracts\Ai\AiUsageUnit;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Exceptions\ApiException;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Tests\Support\AiContractFixture as Fixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture as GatewayFixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    $this->user = User::factory()->create();
    $this->operation = Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.accounting', 'status' => OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($this->operation->id, $this->user->id, []);
    $this->input = Fixture::json(Fixture::input(AiTaskType::SessionSummary));
    GatewayFixture::register(GatewayFixture::manifest());
    config(['ai.routes.SESSION_SUMMARY' => GatewayFixture::policy()]);
    $this->report = new AiUsageReport(
        [new AiUsageUnit('input_tokens', 100, 'token'), new AiUsageUnit('cached_input_tokens', 80, 'token'), new AiUsageUnit('output_tokens', 10, 'token')],
        new AiReportedCost('0.000123456789012345678901', 'USD'),
    );
    $report = $this->report;
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => new AiModelReply(GatewayFixture::output(), usage: $report, providerRequestId: 'req_fixture_01'));
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply(GatewayFixture::output()));
    $this->gateway = fn() => new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([$this->primary, $this->fallback]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
        app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
    );
    $this->generate = fn() => ($this->gateway)()->generate(AiTaskType::SessionSummary, $this->context, $this->input);
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
    DB::disconnect('ai_probe');
    unset($this->gateway, $this->generate, $this->primary, $this->fallback);
});

it('commits the request and call receipt before provider I/O and records exact cost and independent meters', function (): void {
    config(['database.connections.ai_probe' => config('database.connections.pgsql')]);
    $probe = DB::connection('ai_probe');
    $report = $this->report;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($probe, $report): AiModelReply {
        expect($probe->table('ai_requests')->where('state', 'running')->count())->toBe(1)
            ->and($probe->table('ai_provider_calls')->where('state', 'started')->count())->toBe(1)
            ->and($probe->selectOne('SELECT pg_backend_pid() AS pid')->pid)->not->toBe(DB::selectOne('SELECT pg_backend_pid() AS pid')->pid);
        return new AiModelReply(GatewayFixture::output(), usage: $report, providerRequestId: 'req_fixture_01');
    });
    ($this->generate)();
    $call = DB::table('ai_provider_calls')->first();
    expect($call->state)->toBe('accepted')->and($call->cost_amount)->toBe('0.000123456789012345678901')
        ->and($call->cost_currency)->toBe('USD')->and($call->usage_reported)->toBeTrue()
        ->and($call->provider_request_id)->toBe('req_fixture_01')
        ->and(DB::table('ai_usage')->pluck('quantity', 'meter')->all())->toBe(['input_tokens' => 100, 'cached_input_tokens' => 80, 'output_tokens' => 10]);
    $this->assertDatabaseCount('ai_requests', 1);
    expect(DB::table('ai_usage')->where('meter', 'total_tokens')->exists())->toBeFalse();
});

it('stores no request text in metadata and encrypts the checked cache', function (): void {
    ($this->generate)();
    $metadata = json_encode([DB::table('ai_requests')->first(), DB::table('ai_provider_calls')->first(), DB::table('ai_usage')->get()->all()], JSON_THROW_ON_ERROR);
    foreach (['Rules are unavailable.', 'Test fixture instruction.', 'source_not_connected', 'Europe/Helsinki'] as $text) {
        expect($metadata)->not->toContain($text);
    }
    $cache = DB::table('ai_request_results')->value('ciphertext');
    expect($cache)->not->toContain('Rules are unavailable.', 'recommendations');
});

it('retains billable usage for failed, refused, truncated and invalid replies', function (string $mode): void {
    $report = $this->report;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($mode, $report): AiModelReply {
        if ($mode === 'transport_error') {
            throw new AiCallFailure($report, 'req_failed');
        }
        if ($mode === 'invalid') {
            return new AiModelReply('{', usage: $report);
        }
        $status = match ($mode) {
            'refused' => AiModelReplyStatus::Refused, 'truncated' => AiModelReplyStatus::Truncated, default => AiModelReplyStatus::Complete,
        };
        return new AiModelReply(GatewayFixture::output(), $status, $report);
    });
    if ($mode === 'refused') {
        expect(fn() => ($this->generate)())->toThrow(ApiException::class);
    } else {
        ($this->generate)();
    }
    $row = DB::table('ai_provider_calls')->where('position', 1)->first();
    expect($row->state)->toBe($mode === 'invalid' ? 'rejected' : $mode)
        ->and($row->cost_amount)->toBe('0.000123456789012345678901')->and(DB::table('ai_usage')->where('call_id', $row->id)->count())->toBe(3);
})->with(['transport_error', 'refused', 'truncated', 'invalid']);

it('distinguishes unknown usage and cost from explicit zero', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply(GatewayFixture::output(), usage: new AiUsageReport([new AiUsageUnit('output_tokens', 0, 'token')], new AiReportedCost('0', 'EUR'))));
    ($this->generate)();
    $calls = DB::table('ai_provider_calls')->orderBy('position')->get();
    expect($calls[0]->cost_amount)->toBeNull()->and($calls[0]->usage_reported)->toBeFalse()
        ->and($calls[1]->usage_reported)->toBeTrue()->and($calls[1]->cost_amount)->toBe('0.000000000000000000000000')
        ->and(DB::table('ai_usage')->count())->toBe(1);
    $summary = app(UsageSummary::class)->between(new DateTimeImmutable('2026-12-01Z'), new DateTimeImmutable('2026-12-02Z'));
    expect($summary['calls'][1]['unknown_cost_calls'])->toBe('1')->and($summary['costs'][0]['currency'])->toBe('EUR');
});

it('replays the private checked result after config changes without new usage and rechecks access', function (): void {
    ($this->generate)();
    config(['ai.routes' => []]);
    $replay = ($this->generate)();
    expect($replay->replayed)->toBeTrue()->and($this->primary->calls)->toHaveCount(1)
        ->and(DB::table('ai_provider_calls')->count())->toBe(1)->and(DB::table('ai_usage')->count())->toBe(3);
    $this->user->forceFill(['blocked_at' => now()])->save();
    expect(fn() => ($this->generate)())->toThrow(AiResponseRejected::class);
    expect($this->primary->calls)->toHaveCount(1);
});

it('rejects input, task and owner binding changes without another transport call', function (string $mode): void {
    ($this->generate)();
    if ($mode === 'input') {
        $this->input = ' ' . $this->input;
    } elseif ($mode === 'owner') {
        $this->context = new OperationContext($this->operation->id, User::factory()->create()->id, []);
    } else {
        expect(fn() => ($this->gateway)()->generate(AiTaskType::WaterbodyAnalysis, $this->context, $this->input))->toThrow(AiRequestConflict::class);
        return;
    }
    expect(fn() => ($this->generate)())->toThrow(AiRequestConflict::class);
    expect($this->primary->calls)->toHaveCount(1);
})->with(['input', 'task', 'owner']);

it('does not repeat a terminal failed request after a transport becomes available', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => throw new AiCallFailure());
    expect(fn() => ($this->generate)())->toThrow(AiUnavailable::class);
    expect(fn() => ($this->generate)())->toThrow(ApiException::class);
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(1)
        ->and(DB::table('ai_requests')->value('state'))->toBe('failed');
});

it('treats an uncertain transport as potentially billed and never resends automatically', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new LogicException('Private fixture response must not be journalled.'));
    expect(fn() => ($this->generate)())->toThrow(LogicException::class);
    expect(fn() => ($this->generate)())->toThrow(AiRequestIndeterminate::class);
    $call = DB::table('ai_provider_calls')->first();
    expect($call->state)->toBe('indeterminate')->and($call->cost_amount)->toBeNull()->and($call->duration_ms)->toBeNull()
        ->and($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toBe([])
        ->and(json_encode(DB::table('ai_requests')->first(), JSON_THROW_ON_ERROR))->not->toContain('Private fixture');
});

it('refuses a missing or damaged checked cache without a paid retry', function (bool $delete): void {
    ($this->generate)();
    if ($delete) {
        DB::table('ai_request_results')->delete();
    } else {
        DB::table('ai_request_results')->update(['ciphertext' => 'broken']);
    }
    expect(fn() => ($this->generate)())->toThrow(AiRequestIndeterminate::class);
    expect($this->primary->calls)->toHaveCount(1)->and(DB::table('ai_requests')->value('state'))->toBe('indeterminate');
})->with([true, false]);

it('requires committed execution and serialises requests across real PostgreSQL sessions', function (): void {
    expect(fn() => DB::transaction(fn() => ($this->generate)()))->toThrow(LogicException::class);
    config(['database.connections.ai_probe' => config('database.connections.pgsql')]);
    $probe = DB::connection('ai_probe');
    $key = 'ai-accounting:' . $this->operation->id;
    $probe->selectOne('SELECT pg_advisory_lock(hashtextextended(?, 6))', [$key]);
    try {
        expect(fn() => ($this->generate)())->toThrow(AiRequestBusy::class);
    } finally {
        $probe->selectOne('SELECT pg_advisory_unlock(hashtextextended(?, 6))', [$key]);
    }
    expect($this->primary->calls)->toBe([])->and(DB::table('ai_requests')->count())->toBe(0);
    expect(($this->generate)()->replayed)->toBeFalse();
});

it('keeps metadata owner-scoped and removes private cache and usage on account deletion', function (): void {
    ($this->generate)();
    $journal = app(RequestJournal::class);
    expect($journal->forOperation($this->user->id, $this->operation->id))->toHaveCount(1)
        ->and($journal->forOperation(User::factory()->create()->id, $this->operation->id))->toBe([]);
    $this->user->delete();
    foreach (['ai_requests', 'ai_provider_calls', 'ai_usage', 'ai_request_results'] as $table) {
        $this->assertDatabaseCount($table, 0);
    }
});

it('protects immutable reported usage and request identity at the database boundary', function (string $table, string $field, mixed $value): void {
    ($this->generate)();
    expect(fn() => DB::transaction(fn() => DB::table($table)->update([$field => $value])))->toThrow(QueryException::class);
})->with([
    ['ai_usage', 'quantity', 999], ['ai_provider_calls', 'cost_amount', '9'],
    ['ai_provider_calls', 'remote_model', 'changed'], ['ai_requests', 'task_type', 'PHOTO_ANALYSIS'],
    ['ai_requests', 'plan_snapshot', '{}'],
    ['ai_provider_calls', 'state', 'started'], ['ai_requests', 'state', 'running'],
]);

it('does not permit duplicate usage receipts or direct deletion of journal metadata', function (): void {
    ($this->generate)();
    $call = DB::table('ai_provider_calls')->first();
    expect(fn() => app(RequestJournal::class)->receipt($call->id, $this->report, null, 1))->toThrow(LogicException::class);
    foreach (['ai_requests', 'ai_provider_calls', 'ai_usage'] as $table) {
        expect(fn() => DB::transaction(fn() => DB::table($table)->delete()))->toThrow(QueryException::class);
    }
    expect(DB::table('ai_usage')->count())->toBe(3);
});

it('exports exact aggregate meters and reported currencies without private texts or invented totals', function (): void {
    ($this->generate)();
    expect(Artisan::call('ai:usage', ['from' => '2026-12-01', 'until' => '2026-12-02']))->toBe(0);
    $summary = json_decode(Artisan::output(), true, flags: JSON_THROW_ON_ERROR);
    expect($summary['usage'])->toHaveCount(3)->and($summary['requests'][0]['requests'])->toBe('1')
        ->and($summary['costs'][0]['reported_amount'])->toBe('0.000123456789012345678901')
        ->and(Artisan::output())->not->toContain('Rules are unavailable', $this->user->id, 'ciphertext');
    expect(Artisan::call('ai:usage', ['from' => '2026-02-31', 'until' => '2026-12-02']))->toBe(1);
    expect(Artisan::call('ai:usage', ['from' => '2026-12-02', 'until' => '2026-12-01']))->toBe(1);
});

it('keeps provider usage for a reply arriving after the shared deadline', function (): void {
    $clock = (object) ['seconds' => 0.0];
    $report = $this->report;
    $primary = new AiGatewayAdapter('fixture-primary', static function () use ($clock, $report): AiModelReply {
        $clock->seconds = 40.0;
        return new AiModelReply(GatewayFixture::output(), usage: $report);
    });
    $gateway = new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([$primary]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
        app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
        static fn(): float => $clock->seconds,
    );
    expect(fn() => $gateway->generate(AiTaskType::SessionSummary, $this->context, $this->input))->toThrow(AiUnavailable::class);
    expect(DB::table('ai_provider_calls')->value('state'))->toBe('late')
        ->and(DB::table('ai_provider_calls')->value('duration_ms'))->toBe(40000)
        ->and(DB::table('ai_usage')->count())->toBe(3)->and(DB::table('ai_request_results')->count())->toBe(0);
});

it('keeps currencies separate and sums large meter quantities without floating point', function (): void {
    $report = new AiUsageReport([new AiUsageUnit('input_tokens', PHP_INT_MAX, 'token')], new AiReportedCost('0.1', 'USD'));
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => new AiModelReply(GatewayFixture::output(), usage: $report));
    ($this->generate)();
    $operation = Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.accounting-second', 'status' => OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($operation->id, $this->user->id, []);
    $report = new AiUsageReport([new AiUsageUnit('input_tokens', PHP_INT_MAX, 'token')], new AiReportedCost('0.2', 'EUR'));
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => new AiModelReply(GatewayFixture::output(), usage: $report));
    ($this->generate)();
    $summary = app(UsageSummary::class)->between(new DateTimeImmutable('2026-12-01Z'), new DateTimeImmutable('2026-12-02Z'));
    expect($summary['usage'][0]['quantity'])->toBe('18446744073709551614')
        ->and(array_column($summary['costs'], 'currency'))->toBe(['EUR', 'USD']);
    $empty = app(UsageSummary::class)->between(new DateTimeImmutable('2026-12-02Z'), new DateTimeImmutable('2026-12-03Z'));
    expect($empty)->toBe(['requests' => [], 'calls' => [], 'costs' => [], 'usage' => []]);
});

it('does not send a model call for an operation that has not started', function (): void {
    $this->operation->status = OperationStatus::Pending;
    $this->operation->save();
    expect(fn() => ($this->generate)())->toThrow(AiRequestConflict::class);
    expect($this->primary->calls)->toBe([])->and(DB::table('ai_requests')->count())->toBe(0);
});

it('does not resend a committed started call left by a terminated worker', function (): void {
    $requestId = (string) Str::uuid();
    DB::table('ai_requests')->insert(['id' => $requestId, 'operation_id' => $this->operation->id, 'user_id' => $this->user->id,
        'task_type' => 'SESSION_SUMMARY', 'input_sha256' => hash('sha256', $this->input), 'state' => 'running', 'created_at' => now()]);
    $configuration = app(AiTaskRegistry::class)->resolve(AiTaskType::SessionSummary, 'primary/v1');
    app(RequestJournal::class)->startCall(
        new RequestSession($requestId, $this->operation->id),
        1,
        new AiModelCall($configuration, $this->input, '{}', 15.0, hash('sha256', 'fixture-terminated-call')),
    );
    expect(fn() => ($this->generate)())->toThrow(AiRequestIndeterminate::class);
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([])
        ->and(DB::table('ai_provider_calls')->value('state'))->toBe('indeterminate');
});

it('does not replay a checked result copied from a different request cache', function (): void {
    ($this->generate)();
    $firstContext = $this->context;
    $firstRequest = DB::table('ai_requests')->where('operation_id', $this->operation->id)->value('id');
    $otherOperation = Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.accounting-other', 'status' => OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($otherOperation->id, $this->user->id, []);
    ($this->generate)();
    $otherRequest = DB::table('ai_requests')->where('operation_id', $otherOperation->id)->value('id');
    $otherCiphertext = DB::table('ai_request_results')->where('request_id', $otherRequest)->value('ciphertext');
    DB::table('ai_request_results')->where('request_id', $firstRequest)->update(['ciphertext' => $otherCiphertext]);
    $this->context = $firstContext;
    expect(fn() => ($this->generate)())->toThrow(AiRequestIndeterminate::class);
    expect($this->primary->calls)->toHaveCount(2);
});
