<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Exceptions\ApiException;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

function quotaPlainOperation(string $userId): Operation
{
    return Operation::query()->create(['user_id' => $userId, 'type' => 'test.paid', 'status' => OperationStatus::Pending, 'payload' => []]);
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    $this->user = User::factory()->create();
    $this->quotas = app(QuotaService::class);
    $this->balanceId = (string) Str::uuid();
    $this->quotas->allocate(
        $this->balanceId,
        $this->user->id,
        'test.ai',
        3,
        new DateTimeImmutable('2026-12-01T00:00:00Z'),
        new DateTimeImmutable('2026-12-02T00:00:00Z'),
    );
    $this->operation = quotaPlainOperation($this->user->id);
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('reserves and consumes once per logical operation despite repeated lifecycle calls (AC-005)', function (): void {
    $charge = new QuotaCharge('test.ai', 2);
    $first = $this->quotas->reserve($this->user->id, $this->operation->id, $charge);
    expect($this->quotas->reserve($this->user->id, $this->operation->id, $charge)->id)->toBe($first->id);
    foreach (['processing', 'validated', 'commit'] as $method) {
        $this->quotas->{$method}($this->user->id, $this->operation->id);
        $this->quotas->{$method}($this->user->id, $this->operation->id);
    }
    $balance = $this->quotas->balancesFor($this->user->id)[0];
    expect($balance->reservedUnits)->toBe(0)->and($balance->consumedUnits)->toBe(2)->and($balance->availableUnits())->toBe(1)
        ->and(DB::table('quota_ledger')->orderBy('sequence')->pluck('event')->all())->toBe(['ALLOCATED','CREATED','QUOTA_RESERVED','PROCESSING','VALIDATED','COMMITTED']);
});

it('releases without spending exactly once at any unfinished state (AC-006)', function (string $stage): void {
    $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 2));
    if ($stage !== 'reserved') {
        $this->quotas->processing($this->user->id, $this->operation->id);
    }
    if ($stage === 'validated') {
        $this->quotas->validated($this->user->id, $this->operation->id);
    }
    $this->quotas->release($this->user->id, $this->operation->id);
    $this->quotas->release($this->user->id, $this->operation->id);
    $balance = $this->quotas->balancesFor($this->user->id)[0];
    expect($balance->availableUnits())->toBe(3)->and($balance->reservedUnits)->toBe(0)->and($balance->consumedUnits)->toBe(0)
        ->and(DB::table('quota_ledger')->where('event', 'RELEASED')->count())->toBe(1);
})->with(['reserved','processing','validated']);

it('rejects changed charges and illegal transitions without changing counters', function (): void {
    $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 1));
    foreach ([fn() => $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 2)),
        fn() => $this->quotas->commit($this->user->id, $this->operation->id)] as $invalid) {
        expect($invalid)->toThrow(ApiException::class);
    }
    $this->quotas->release($this->user->id, $this->operation->id);
    expect(fn() => $this->quotas->commit($this->user->id, $this->operation->id))->toThrow(ApiException::class)
        ->and($this->quotas->balancesFor($this->user->id)[0]->availableUnits())->toBe(3);
});

it('does not invent an allowance or overdraw an existing balance', function (): void {
    expect(fn() => $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 4)))->toThrow(ApiException::class)
        ->and(fn() => $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('not.configured', 1)))->toThrow(ApiException::class)
        ->and(DB::table('quota_reservations')->count())->toBe(0)
        ->and($this->quotas->balancesFor($this->user->id)[0]->availableUnits())->toBe(3);
});

it('never reveals or changes another owners operation or reservation', function (): void {
    $other = User::factory()->create();
    $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 1));
    expect($this->quotas->reservation($other->id, $this->operation->id))->toBeNull();
    foreach (['processing','validated','commit','release'] as $method) {
        try {
            $this->quotas->{$method}($other->id, $this->operation->id);
            test()->fail('Must reject foreign ownership');
        } catch (ApiException $error) {
            expect($error->errorCode)->toBe('not_found');
        }
    }
    expect(fn() => $this->quotas->reserve($other->id, $this->operation->id, new QuotaCharge('test.ai', 1)))->toThrow(ApiException::class);
});

it('keeps accepted reservations on their original period across expiration', function (): void {
    $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 2));
    $nextId = (string) Str::uuid();
    $this->quotas->allocate($nextId, $this->user->id, 'test.ai', 5, new DateTimeImmutable('2026-12-02T00:00:00Z'), new DateTimeImmutable('2026-12-03T00:00:00Z'));
    CarbonImmutable::setTestNow('2026-12-02T00:00:00Z');
    $this->quotas->processing($this->user->id, $this->operation->id);
    $this->quotas->validated($this->user->id, $this->operation->id);
    $this->quotas->commit($this->user->id, $this->operation->id);
    expect($this->quotas->balancesFor($this->user->id)[0]->id)->toBe($nextId)
        ->and($this->quotas->balancesFor($this->user->id)[0]->availableUnits())->toBe(5)
        ->and(DB::table('quota_balances')->where('id', $this->balanceId)->value('consumed_units'))->toBe(2);
});

it('enforces half-open allocation periods and rejects overlapping grants', function (): void {
    expect(fn() => $this->quotas->allocate(
        (string) Str::uuid(),
        $this->user->id,
        'test.ai',
        3,
        new DateTimeImmutable('2026-12-01T23:00:00Z'),
        new DateTimeImmutable('2026-12-03T00:00:00Z'),
    ))->toThrow(ApiException::class);
    CarbonImmutable::setTestNow('2026-12-02T00:00:00Z');
    expect($this->quotas->balancesFor($this->user->id))->toBe([])
        ->and(fn() => $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 1)))->toThrow(ApiException::class);
});

it('makes administrator allocations and adjustments idempotent and protects existing usage', function (): void {
    $this->quotas->allocate($this->balanceId, $this->user->id, 'test.ai', 3, new DateTimeImmutable('2026-12-01T00:00:00Z'), new DateTimeImmutable('2026-12-02T00:00:00Z'));
    $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 2));
    expect(fn() => $this->quotas->setLimit($this->user->id, $this->balanceId, 1, (string) Str::uuid()))->toThrow(ApiException::class);
    $key = (string) Str::uuid();
    $this->quotas->setLimit($this->user->id, $this->balanceId, 5, $key);
    $this->quotas->setLimit($this->user->id, $this->balanceId, 5, $key);
    expect(fn() => $this->quotas->setLimit($this->user->id, $this->balanceId, 6, $key))->toThrow(ApiException::class)
        ->and(DB::table('quota_balances')->count())->toBe(1)
        ->and(DB::table('quota_ledger')->where('event', 'LIMIT_CHANGED')->count())->toBe(1)
        ->and($this->quotas->balancesFor($this->user->id)[0]->availableUnits())->toBe(3);
});

it('enforces the budget invariant and owner foreign keys in PostgreSQL itself', function (): void {
    expect(fn() => DB::transaction(fn() => DB::table('quota_balances')->where('id', $this->balanceId)->update(['reserved_units' => 4])))->toThrow(QueryException::class);
    $other = User::factory()->create();
    expect(fn() => DB::transaction(fn() => DB::table('quota_reservations')->insert(['id' => (string) Str::uuid(), 'operation_id' => $this->operation->id,
        'user_id' => $other->id,'balance_id' => $this->balanceId,'resource' => 'test.ai','units' => 1,'state' => 'QUOTA_RESERVED','created_at' => now(),'updated_at' => now()])))->toThrow(QueryException::class);
});

it('deletes quota records with account deletion without preventing privacy cleanup', function (): void {
    $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 1));
    $this->user->delete();
    expect(DB::table('quota_reservations')->count())->toBe(0)->and(DB::table('quota_balances')->count())->toBe(0)->and(DB::table('quota_ledger')->count())->toBe(0);
});

it('exposes only the authenticated active balances and rejects guests', function (): void {
    $this->getJson('/api/v1/quota')->assertUnauthorized();
    $other = User::factory()->create();
    $token = $this->postJson('/api/v1/auth/login', ['email' => $other->email,'password' => 'password','device' => device()])->json('data.access_token');
    $this->getJson('/api/v1/quota?user_id=' . $this->user->id, bearer($token))->assertOk()->assertJsonPath('data', []);
    $token = $this->postJson('/api/v1/auth/login', ['email' => $this->user->email,'password' => 'password','device' => device()])->json('data.access_token');
    $this->getJson('/api/v1/quota', bearer($token))->assertOk()->assertJsonPath('data.0.available_units', 3)->assertJsonMissingPath('data.0.user_id');
});

it('requires explicit administrative periods and retry keys without normalising invalid dates', function (): void {
    $arguments = ['user' => $this->user->id,'resource' => 'test.extra','units' => '2','--id' => (string) Str::uuid(),
        '--from' => '2026-02-30T00:00:00Z','--until' => '2026-04-01T00:00:00Z'];
    expect(Artisan::call('quota:allocate', $arguments))->toBe(1);
});

it('treats UUID casing as the same owner, allocation, operation and retry key', function (): void {
    $user = strtoupper($this->user->id);
    $balance = strtoupper($this->balanceId);
    $this->quotas->allocate($balance, $user, 'test.ai', 3, new DateTimeImmutable('2026-12-01T00:00:00Z'), new DateTimeImmutable('2026-12-02T00:00:00Z'));
    $key = strtoupper((string) Str::uuid());
    $this->quotas->setLimit($user, $balance, 4, $key);
    $this->quotas->setLimit($user, $balance, 4, $key);
    $reservation = $this->quotas->reserve($user, strtoupper($this->operation->id), new QuotaCharge('test.ai', 1));
    expect($reservation->operationId)->toBe($this->operation->id)
        ->and($this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.ai', 1))->id)->toBe($reservation->id);
});

it('preserves microsecond period boundaries without activating a period early', function (): void {
    $this->quotas->allocate(
        (string) Str::uuid(),
        $this->user->id,
        'test.precise',
        1,
        new DateTimeImmutable('2026-12-01T12:00:00.500000Z'),
        new DateTimeImmutable('2026-12-01T12:00:01.500000Z'),
    );
    CarbonImmutable::setTestNow('2026-12-01T12:00:00.250000Z');
    expect(fn() => $this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.precise', 1)))->toThrow(ApiException::class);
    CarbonImmutable::setTestNow('2026-12-01T12:00:00.750000Z');
    expect($this->quotas->reserve($this->user->id, $this->operation->id, new QuotaCharge('test.precise', 1))->state)->toBe(QuotaState::Reserved);
    CarbonImmutable::setTestNow('2026-12-01T12:00:01.500000Z');
    expect(array_map(fn($balance) => $balance->resource, $this->quotas->balancesFor($this->user->id)))->not->toContain('test.precise');
});

it('allocates and updates explicit limits from the trusted console with an audit trail', function (): void {
    $id = (string) Str::uuid();
    $allocate = ['user' => $this->user->id,'resource' => 'test.console','units' => '2','--id' => $id,
        '--from' => '2026-12-01T00:00:00Z','--until' => '2026-12-02T00:00:00Z'];
    expect(Artisan::call('quota:allocate', $allocate))->toBe(0);
    expect(Artisan::call('quota:allocate', $allocate))->toBe(0);
    $update = ['user' => $this->user->id,'balance' => $id,'units' => '4','--key' => (string) Str::uuid()];
    expect(Artisan::call('quota:set-limit', $update))->toBe(0);
    expect(Artisan::call('quota:set-limit', $update))->toBe(0);
    expect(DB::table('quota_ledger')->where('balance_id', $id)->count())->toBe(2)
        ->and(DB::table('audit_logs')->where('subject_id', $id)->count())->toBe(2);
});
