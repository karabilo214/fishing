<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Quota\Events\QuotaConsumed;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Str;

final class PaidQuotaTestHandler implements QuotaOperationHandler
{
    public int $calls = 0;
    public function type(): string
    {
        return 'test.paid-quota';
    }
    public function queue(): string
    {
        return 'default';
    }
    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge('test.paid-quota', 1);
    }
    public function handle(OperationContext $context): array
    {
        $this->calls++;
        if (($context->payload['mode'] ?? null) === 'expected') {
            throw ApiException::of(ErrorCode::Conflict);
        }
        if (($context->payload['mode'] ?? null) === 'transient' && $this->calls === 1) {
            throw new RuntimeException('Temporary upstream failure');
        }
        return ['accepted' => true, 'provider_calls' => 3];
    }
    public function validateResult(OperationContext $context, array $result): array
    {
        if (($context->payload['mode'] ?? null) === 'invalid') {
            throw ApiException::of(ErrorCode::ValidationFailed);
        }
        return $result;
    }
}

beforeEach(function (): void {
    Carbon\CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    Queue::fake();
    $this->handler = new PaidQuotaTestHandler();
    app()->instance(PaidQuotaTestHandler::class, $this->handler);
    app()->tag([PaidQuotaTestHandler::class], OperationHandler::TAG);
    $this->user = User::factory()->create();
    $this->quotas = app(QuotaService::class);
    $this->balanceId = (string) Str::uuid();
    $this->quotas->allocate($this->balanceId, $this->user->id, 'test.paid-quota', 2, new DateTimeImmutable('2026-01-01T00:00:00Z'), new DateTimeImmutable('2027-01-01T00:00:00Z'));
});

afterEach(function (): void {
    Carbon\CarbonImmutable::setTestNow();
});

it('reserves before queueing and spends once after validation irrespective of internal calls', function (): void {
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', [], (string) Str::uuid());
    expect($this->handler->calls)->toBe(0)->and($this->quotas->reservation($this->user->id, $operation->id)->state)->toBe(QuotaState::Reserved);
    Queue::assertPushed(RunOperation::class);
    $job = new RunOperation($operation->id);
    $job->handle(app(OperationService::class));
    $job->handle(app(OperationService::class));
    $job->failed(new RuntimeException('Late obsolete failure'));
    expect($this->handler->calls)->toBe(1)->and($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1)
        ->and(Operation::query()->findOrFail($operation->id)->status)->toBe(OperationStatus::Succeeded)
        ->and($this->quotas->reservation($this->user->id, $operation->id)->state)->toBe(QuotaState::Committed);
});

it('releases the quota on execution or validation failure and never exposes the invalid result', function (string $mode): void {
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['mode' => $mode], (string) Str::uuid());
    (new RunOperation($operation->id))->handle(app(OperationService::class));
    $stored = Operation::query()->findOrFail($operation->id);
    expect($stored->status)->toBe(OperationStatus::Failed)->and($stored->result)->toBeNull()
        ->and($this->quotas->balancesFor($this->user->id)[0]->availableUnits())->toBe(2)
        ->and($this->quotas->reservation($this->user->id, $operation->id)->state)->toBe(QuotaState::Released);
})->with(['expected','invalid']);

it('retains one reservation across transient retries and releases on terminal failure', function (): void {
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['mode' => 'transient'], (string) Str::uuid());
    $job = new RunOperation($operation->id);
    expect(fn() => $job->handle(app(OperationService::class)))->toThrow(RuntimeException::class);
    expect($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(1);
    $job->failed(new RuntimeException('Retry budget exhausted'));
    $job->failed(new RuntimeException('Repeated failure callback'));
    expect($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(0)
        ->and($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(0)
        ->and(DB::table('quota_ledger')->where('event', 'RELEASED')->count())->toBe(1);
});

it('retries infrastructure failures without reserving or consuming twice', function (): void {
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['mode' => 'transient'], (string) Str::uuid());
    $job = new RunOperation($operation->id);
    expect(fn() => $job->handle(app(OperationService::class)))->toThrow(RuntimeException::class);
    $job->handle(app(OperationService::class));
    expect($this->handler->calls)->toBe(2)->and($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1)
        ->and(DB::table('quota_ledger')->where('event', 'QUOTA_RESERVED')->count())->toBe(1);
});

it('rolls quota consumption back if storing the operation result fails', function (): void {
    Event::fake([QuotaConsumed::class]);
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', [], (string) Str::uuid());
    $failOnce = true;
    Operation::saving(function (Operation $row) use ($operation, &$failOnce): void {
        if ($row->id === $operation->id && $row->status === OperationStatus::Succeeded && $failOnce) {
            $failOnce = false;
            throw new RuntimeException('Simulated result persistence failure');
        }
    });
    $job = new RunOperation($operation->id);
    expect(fn() => $job->handle(app(OperationService::class)))->toThrow(RuntimeException::class);
    expect($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(0)
        ->and($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(1)
        ->and($this->quotas->reservation($this->user->id, $operation->id)->state)->toBe(QuotaState::Processing);
    Event::assertNotDispatched(QuotaConsumed::class);
    $job->handle(app(OperationService::class));
    expect($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1);
    Event::assertDispatchedTimes(QuotaConsumed::class, 1);
});

it('does not create or queue an operation when no units are available', function (): void {
    $this->quotas->setLimit($this->user->id, $this->balanceId, 0, (string) Str::uuid());
    expect(fn() => app(Operations::class)->start($this->user->id, 'test.paid-quota', [], (string) Str::uuid()))->toThrow(ApiException::class)
        ->and(Operation::query()->count())->toBe(0)->and(DB::table('quota_reservations')->count())->toBe(0);
    Queue::assertNothingPushed();
});

it('replays an idempotent HTTP start without another reservation or a client-supplied charge', function (): void {
    Route::middleware(['api','auth:sanctum','account.active','idempotent:required'])->post('api/v1/_test/paid-quota', function (Request $request) {
        return OperationResource::accepted(app(Operations::class)->start((string) $request->user()->getAuthIdentifier(), 'test.paid-quota', $request->only(['mode','units']), (string) $request->header('Idempotency-Key')));
    });
    $token = $this->postJson('/api/v1/auth/login', ['email' => $this->user->email,'password' => 'password','device' => device()])->json('data.access_token');
    $headers = [...bearer($token),'Idempotency-Key' => (string) Str::uuid()];
    $first = $this->postJson('/api/v1/_test/paid-quota', ['units' => 100], $headers)->assertStatus(202)->json('data.id');
    $this->postJson('/api/v1/_test/paid-quota', ['units' => 100], $headers)->assertStatus(202)->assertHeader('Idempotent-Replayed', 'true')->assertJsonPath('data.id', $first);
    expect(DB::table('quota_reservations')->count())->toBe(1)->and($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(1);
    Queue::assertPushed(RunOperation::class, 1);
});

it('does not execute or cancel a duplicate job while another PostgreSQL session owns it', function (): void {
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', [], (string) Str::uuid());
    config(['database.connections.quota_probe' => config('database.connections.pgsql')]);
    $probe = DB::connection('quota_probe');
    $key = 'operation-run:' . $operation->id;
    $probe->selectOne('SELECT pg_advisory_lock(hashtextextended(?, 1))', [$key], false);
    $job = new RunOperation($operation->id);
    try {
        $job->handle(app(OperationService::class));
        $job->failed(new RuntimeException('Obsolete duplicate failure'));
        expect($this->handler->calls)->toBe(0)
            ->and(Operation::query()->findOrFail($operation->id)->status)->toBe(OperationStatus::Pending)
            ->and($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(1);
    } finally {
        $probe->selectOne('SELECT pg_advisory_unlock(hashtextextended(?, 1))', [$key], false);
        DB::purge('quota_probe');
    }
    $job->handle(app(OperationService::class));
    expect($this->handler->calls)->toBe(1)->and($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1);
});

it('recovers the same finished operation after loss of request cache and process state', function (): void {
    $key = (string) Str::uuid();
    $operation = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['mode' => 'ok'], $key);
    (new RunOperation($operation->id))->handle(app(OperationService::class));
    app('cache')->flush();
    app()->forgetInstance(OperationService::class);
    $recovered = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['mode' => 'ok'], $key);
    expect($recovered->id)->toBe($operation->id)->and($recovered->status)->toBe(OperationStatus::Succeeded)
        ->and($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1)
        ->and($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(0);
    Queue::assertPushed(RunOperation::class, 1);
});

it('requeues an unfinished durable operation and rejects a changed payload under its key', function (): void {
    $key = (string) Str::uuid();
    $first = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['b' => 2,'a' => 1], $key);
    $retry = app(Operations::class)->start($this->user->id, 'test.paid-quota', ['a' => 1,'b' => 2], $key);
    expect($retry->id)->toBe($first->id)->and(DB::table('quota_reservations')->count())->toBe(1);
    Queue::assertPushed(RunOperation::class, fn(RunOperation $job) => $job->operationId === $first->id);
    Queue::assertPushed(RunOperation::class, 2);
    try {
        app(Operations::class)->start($this->user->id, 'test.paid-quota', ['a' => 3], $key);
        test()->fail('Changed payload must fail');
    } catch (ApiException $error) {
        expect($error->errorCode)->toBe('idempotency_key_reused');
    }
    expect($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(1);
});

it('requires a stable request key for a billable operation', function (): void {
    try {
        app(Operations::class)->start($this->user->id, 'test.paid-quota');
        test()->fail('Missing key must fail');
    } catch (ApiException $error) {
        expect($error->errorCode)->toBe('idempotency_key_required');
    }
    expect(Operation::query()->count())->toBe(0);
    Queue::assertNothingPushed();
});

it('releases a committed reservation when sending the queue job fails after commit', function (): void {
    $dispatcher = Mockery::mock(Illuminate\Contracts\Bus\Dispatcher::class);
    $dispatcher->shouldReceive('dispatch')->once()->andReturnUsing(function (): void {
        DB::afterCommit(static function (): void {
            throw new RuntimeException('Queue delivery failed');
        });
    });
    app()->instance(Illuminate\Contracts\Bus\Dispatcher::class, $dispatcher);
    $key = (string) Str::uuid();
    expect(fn() => app(Operations::class)->start($this->user->id, 'test.paid-quota', [], $key))->toThrow(RuntimeException::class);
    $stored = Operation::query()->firstOrFail();
    expect($stored->status)->toBe(OperationStatus::Failed)
        ->and($this->quotas->balancesFor($this->user->id)[0]->availableUnits())->toBe(2)
        ->and($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(0)
        ->and($this->quotas->reservation($this->user->id, $stored->id)->state)->toBe(QuotaState::Released);
    expect(app(Operations::class)->start($this->user->id, 'test.paid-quota', [], $key)->id)->toBe($stored->id);
});
