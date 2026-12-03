<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Sync\PreservesJsonInput;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use App\Shared\Exceptions\ApiException;
use App\Shared\Infrastructure\Sync\SyncService;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

final class PrivateSyncFixture implements SyncEntity, PreservesJsonInput
{
    public int $calls = 0;

    public function name(): string
    {
        return 'privacy_fixture';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        return [];
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        $this->calls++;
        return SyncResult::applied(1, ['private_note' => 'private-history-sentinel', 'point' => ['latitude' => 61.123, 'longitude' => 24.456], 'empty_object' => (object) [], 'received' => $operation->data]);
    }
}

beforeEach(function (): void {
    $this->owner = User::factory()->create()->id;
    $this->fixture = new PrivateSyncFixture();
    app()->instance(PrivateSyncFixture::class, $this->fixture);
    app()->tag([PrivateSyncFixture::class], SyncEntity::TAG);
    $this->service = app(SyncService::class);
    $this->operation = new SyncOperation((string) Str::uuid(), 'privacy_fixture', (string) Str::uuid(), SyncAction::Upsert, null, []);
});

it('encrypts private replay results while retaining exact idempotent responses', function (): void {
    $first = $this->service->push($this->owner, [$this->operation]);
    $stored = DB::table('sync_operations')->where('op_id', $this->operation->opId)->value('result');
    expect($stored)->toBeString()->not->toContain('private-history-sentinel')->not->toContain('61.123');
    expect(json_decode($stored, true, flags: JSON_THROW_ON_ERROR)['storage_version'])->toBe('encrypted-sync-result/v1');
    $second = $this->service->push($this->owner, [$this->operation]);
    expect(json_encode($second[$this->operation->opId]->toArray(), JSON_THROW_ON_ERROR))->toBe(json_encode($first[$this->operation->opId]->toArray(), JSON_THROW_ON_ERROR))
        ->and($this->fixture->calls)->toBe(1);
});

it('replays legacy results without applying the operation again', function (): void {
    $result = SyncResult::applied(7, ['private_note' => 'legacy-result']);
    DB::table('sync_operations')->insert([
        'user_id' => $this->owner, 'op_id' => $this->operation->opId,
        'entity' => $this->operation->entity, 'record_id' => $this->operation->id,
        'result' => json_encode($result->toArray(), JSON_THROW_ON_ERROR), 'created_at' => now(),
    ]);
    $response = $this->service->push($this->owner, [$this->operation]);
    expect($response[$this->operation->opId]->toArray())->toBe($result->toArray())
        ->and($this->fixture->calls)->toBe(0);
});

it('fails closed on a damaged encrypted replay without exposing its contents', function (): void {
    DB::table('sync_operations')->insert([
        'user_id' => $this->owner, 'op_id' => $this->operation->opId,
        'entity' => $this->operation->entity, 'record_id' => $this->operation->id,
        'result' => json_encode(['storage_version' => 'encrypted-sync-result/v1', 'ciphertext' => 'private-damaged-sentinel'], JSON_THROW_ON_ERROR), 'created_at' => now(),
    ]);
    try {
        $this->service->push($this->owner, [$this->operation]);
        $this->fail('Damaged replay was accepted.');
    } catch (ApiException $error) {
        expect($error->status)->toBe(503)->and($error->getPrevious())->toBeNull()
            ->and($error->getMessage())->not->toContain('private-damaged-sentinel');
    }
    expect($this->fixture->calls)->toBe(0);
});

it('binds encrypted replay results to their account and operation', function (): void {
    $this->service->push($this->owner, [$this->operation]);
    $ciphertext = DB::table('sync_operations')->where('op_id', $this->operation->opId)->value('result');
    $other = new SyncOperation((string) Str::uuid(), 'privacy_fixture', (string) Str::uuid(), SyncAction::Upsert, null, []);
    DB::table('sync_operations')->insert([
        'user_id' => $this->owner, 'op_id' => $other->opId,
        'entity' => $other->entity, 'record_id' => $other->id,
        'result' => $ciphertext, 'created_at' => now(),
    ]);
    expect(fn() => $this->service->push($this->owner, [$other]))->toThrow(ApiException::class);
    expect($this->fixture->calls)->toBe(1);
});

it('lets explicitly opted-in history entities validate original JSON values', function (): void {
    $operation = new SyncOperation(
        (string) Str::uuid(),
        'privacy_fixture',
        (string) Str::uuid(),
        SyncAction::Upsert,
        null,
        ['source' => ['text' => 'trimmed', 'unknown' => null]],
        '{"source":{"text":" trimmed\\n ","unknown":""}}',
    );
    $result = $this->service->push($this->owner, [$operation])[$operation->opId];
    expect($result->record['received'])->toBe(['source' => ['text' => " trimmed\n ", 'unknown' => '']]);
});
